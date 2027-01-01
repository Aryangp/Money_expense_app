import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/expense.dart';
import '../models/sms_message.dart';
import '../repositories/expense_repository.dart';
import 'sms_service.dart';
import 'ai_service.dart';

class SyncResult {
  final int scanned;
  final int synced;
  final int skippedRateLimit;
  final List<Expense> addedExpenses;

  SyncResult({
    required this.scanned,
    required this.synced,
    required this.skippedRateLimit,
    required this.addedExpenses,
  });
}

class SyncService {
  final SmsService _smsService = SmsService();
  final AiService _aiService = AiService();
  final ExpenseRepository repository;

  // Regex patterns to parse transaction values locally
  static final RegExp _creditKeywords = RegExp(
    r'(credited|received|refund|deposited|added|salary)',
    caseSensitive: false,
  );

  static final RegExp _debitKeywords = RegExp(
    r'(debited|spent|paid|payment|txn|charge|withdrawn|transfer|purchase|sent)',
    caseSensitive: false,
  );

  static final RegExp _verbAmountRegex = RegExp(
    r'(?:debited|spent|paid|withdrawn|credited|received|deposited|refunded|transfer|sent|txn|charge|withdrew|payment of|transfer of|txn of|amt of|amount of)\s*(?:by|with|to)?\s*(?:rs\.?|inr|₹)\s*([0-9,]+(?:\.[0-9]+)?)',
    caseSensitive: false,
  );

  static final RegExp _amountVerbRegex = RegExp(
    r'(?:rs\.?|inr|₹)\s*([0-9,]+(?:\.[0-9]+)?)\s*(?:has been\s+)?(?:debited|credited|spent|paid|deposited|withdrawn|refunded|sent)',
    caseSensitive: false,
  );

  static final RegExp _anyAmountRegex = RegExp(
    r'(?:rs\.?|inr|₹)\s*([0-9,]+(?:\.[0-9]+)?)',
    caseSensitive: false,
  );

  static final RegExp _merchantRegex = RegExp(
    r'(?:to|at|for|transfer to|payment to|info:)\s+([a-zA-Z0-9\s\*]{3,25}?)(?=\s+(?:on|using|via|at|from|ref|card|xx|a/c|bal|available|balance|not you)|$|\.|\r|\n)',
    caseSensitive: false,
  );

  SyncService({required this.repository});

  /// Local regex parser to extract transaction fields without AI API tokens
  Map<String, dynamic>? parseLocally(String body, String sender) {
    try {
      final lowerBody = body.toLowerCase();

      // 1. Filter out non-transactional / non-bank messages immediately
      if (lowerBody.contains('passbook') ||
          lowerBody.contains('epfo') ||
          lowerBody.contains('pf balance') ||
          lowerBody.contains('contribution of') ||
          lowerBody.contains('due month') ||
          lowerBody.contains('plan rental') ||
          lowerBody.contains('connection type') ||
          lowerBody.contains('welcome to') ||
          lowerBody.contains('bill generation') ||
          lowerBody.contains('registered mobile') ||
          lowerBody.contains('registered email') ||
          lowerBody.contains('claim ott') ||
          lowerBody.contains('useful links') ||
          lowerBody.contains('offer details') ||
          lowerBody.contains('otp') ||
          lowerBody.contains('one time password') ||
          lowerBody.contains('verification code') ||
          lowerBody.contains('security code')) {
        return null; // Ignore non-bank noise
      }

      // Check marketing & loan spam
      if (lowerBody.contains('loan') ||
          lowerBody.contains('apply') ||
          lowerBody.contains('approved') ||
          lowerBody.contains('pre-approved') ||
          lowerBody.contains('offer') ||
          lowerBody.contains('eligible') ||
          lowerBody.contains('discount') ||
          lowerBody.contains('promo') ||
          lowerBody.contains('win') ||
          lowerBody.contains('cashback up to') ||
          lowerBody.contains('nav of') ||
          lowerBody.contains('folio no')) {
        return null; // Ignore spam advertising & investment updates
      }

      // Filter out pure balance statements
      final hasDebitOrCredit = _creditKeywords.hasMatch(lowerBody) || _debitKeywords.hasMatch(lowerBody);
      if (!hasDebitOrCredit) {
        return null;
      }

      // 2. Extract Amount
      double? amount;

      // Try Verb -> Amount pattern
      var match = _verbAmountRegex.firstMatch(lowerBody);
      if (match != null) {
        amount = double.tryParse(match.group(1)!.replaceAll(',', ''));
      }

      // Try Amount -> Verb pattern
      if (amount == null) {
        match = _amountVerbRegex.firstMatch(lowerBody);
        if (match != null) {
          amount = double.tryParse(match.group(1)!.replaceAll(',', ''));
        }
      }

      // Try Any amount while ignoring available balances
      if (amount == null) {
        final allMatches = _anyAmountRegex.allMatches(lowerBody);
        for (final m in allMatches) {
          final startIdx = m.start;
          final lookbackStart = startIdx - 25 < 0 ? 0 : startIdx - 25;
          final contextBefore = lowerBody.substring(lookbackStart, startIdx);

          if (contextBefore.contains('bal') ||
              contextBefore.contains('balance') ||
              contextBefore.contains('limit') ||
              contextBefore.contains('avail') ||
              contextBefore.contains('avl')) {
            continue; // Skip available balance number
          }

          final val = double.tryParse(m.group(1)!.replaceAll(',', ''));
          if (val != null && val > 0) {
            amount = val;
            break;
          }
        }
      }

      if (amount == null || amount <= 0) return null;

      // 3. Extract Type
      String type = 'debit';
      if (_creditKeywords.hasMatch(lowerBody)) {
        type = 'credit';
      } else if (_debitKeywords.hasMatch(lowerBody)) {
        type = 'debit';
      }

      // 4. Extract Merchant
      String merchant = '';
      final merchantMatch = _merchantRegex.firstMatch(body);
      if (merchantMatch != null) {
        merchant = merchantMatch.group(1)!.trim();
        merchant = merchant.replaceAll(RegExp(r'\s+'), ' ');
      }

      if (merchant.isEmpty || merchant.length < 3) {
        merchant = _cleanSenderName(sender);
      }

      // Guess Category locally
      String category = 'Others';
      if (lowerBody.contains('swiggy') || lowerBody.contains('zomato') || lowerBody.contains('starbucks') || lowerBody.contains('food')) {
        category = 'Food';
      } else if (lowerBody.contains('uber') || lowerBody.contains('ola') || lowerBody.contains('cab') || lowerBody.contains('travel')) {
        category = 'Travel';
      } else if (lowerBody.contains('bill') || lowerBody.contains('electricity') || lowerBody.contains('recharge')) {
        category = 'Bills';
      } else if (lowerBody.contains('salary')) {
        category = 'Salary';
      }

      return {
        'amount': amount,
        'type': type,
        'merchant': merchant,
        'category': category,
      };
    } catch (e) {
      debugPrint('Local regex parser error: $e');
      return null;
    }
  }

  /// Clean raw numeric/alpha bank sender headers (e.g. "AD-HDFCBK" -> "HDFC Bank")
  String _cleanSenderName(String sender) {
    final clean = sender.replaceAll(RegExp(r'^[A-Z]{2}-'), '').toUpperCase();
    if (clean.contains('HDFCBK') || clean.contains('HDFC')) return 'HDFC Bank';
    if (clean.contains('KOTAK')) return 'Kotak Bank';
    if (clean.contains('ICICI')) return 'ICICI Bank';
    if (clean.contains('SBI')) return 'SBI Bank';
    if (clean.contains('PAYTM')) return 'Paytm';
    if (clean.contains('PHONEPE') || clean.contains('YBL')) return 'PhonePe';
    if (clean.contains('ZOMATO')) return 'Zomato';
    if (clean.contains('SWIGGY')) return 'Swiggy';
    return clean;
  }

  SmsService get smsService => _smsService;

  /// Sync messages received today specifically
  Future<SyncResult> syncTodayMessages() async {
    return runAutoSync(todayOnly: true);
  }

  /// Automated Orchestration Sync logic
  Future<SyncResult> runAutoSync({bool todayOnly = false, bool forceRescan = false}) async {
    final List<Expense> addedExpenses = [];
    int skippedRateLimit = 0;
    int scannedCount = 0;

    try {
      final hasPerm = await _smsService.hasPermissions();
      if (!hasPerm) {
        // Ask for permissions
        final granted = await _smsService.requestPermissions();
        if (!granted) {
          return SyncResult(scanned: 0, synced: 0, skippedRateLimit: 0, addedExpenses: []);
        }
      }

      final recentSms = await _smsService.getRecentTransactions();
      final parsedIds = forceRescan ? <String>{} : await repository.getParsedSmsIds();
      final apiKey = await repository.getGeminiApiKey();

      // Filter today's messages if requested
      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day);
      final candidateSms = todayOnly
          ? recentSms.where((msg) => msg.date.isAfter(todayStart) || msg.date.isAtSameMomentAs(todayStart)).toList()
          : recentSms;

      // Find new messages that haven't been parsed yet
      final newMessages = candidateSms.where((msg) => !parsedIds.contains(msg.id)).toList();
      scannedCount = newMessages.length;

      int apiCallCount = 0;
      for (var msg in newMessages) {
        // 1. Try local regex parsing first (saves API key tokens)
        final localResult = parseLocally(msg.body, msg.sender);
        
        if (localResult != null && 
            localResult['merchant'] != null && 
            localResult['merchant'].toString().isNotEmpty && 
            !localResult['merchant'].toString().contains(RegExp(r'^\d+$')) &&
            localResult['amount'] > 0) {
          // Local parsing succeeded! Save immediately and skip Gemini API
          final expense = Expense(
            id: DateTime.now().millisecondsSinceEpoch.toString() + '_' + msg.id,
            amount: localResult['amount'],
            type: localResult['type'],
            merchant: localResult['merchant'],
            date: msg.date,
            category: localResult['category'],
            originalSmsId: msg.id,
          );
          
          await repository.addExpense(expense);
          await repository.markSmsAsParsed(msg.id);
          addedExpenses.add(expense);
          continue;
        }

        // 2. Fallback to Gemini AI if local parse was incomplete/ambiguous
        if (apiKey.isNotEmpty) {
          if (apiCallCount >= 5) {
            // Cap background sync at 5 API requests per run to avoid hitting free-tier limits
            skippedRateLimit++;
            continue;
          }

          apiCallCount++;
          // Introduce 1.5-second delay to safeguard RPM constraints
          if (apiCallCount > 1) {
            await Future.delayed(const Duration(milliseconds: 1500));
          }

          final aiResult = await _aiService.parseTransactionSMS(msg.body, apiKey);
          if (aiResult != null) {
            final amt = (aiResult['amount'] as num?)?.toDouble() ?? 0.0;
            if (amt > 0) {
              final expense = Expense(
                id: DateTime.now().millisecondsSinceEpoch.toString() + '_' + msg.id,
                amount: amt,
                type: aiResult['type'] as String? ?? 'debit',
                merchant: aiResult['merchant'] as String? ?? _cleanSenderName(msg.sender),
                date: msg.date,
                category: aiResult['category'] as String? ?? 'Others',
                originalSmsId: msg.id,
              );

              await repository.addExpense(expense);
              await repository.markSmsAsParsed(msg.id);
              addedExpenses.add(expense);
            } else {
              // Non-transactional alert: mark parsed to avoid checking it again
              await repository.markSmsAsParsed(msg.id);
            }
          } else {
            // If AI failed, perform a fallback parsing using whatever partial regex we had
            if (localResult != null && localResult['amount'] > 0) {
              final expense = Expense(
                id: DateTime.now().millisecondsSinceEpoch.toString() + '_' + msg.id,
                amount: localResult['amount'],
                type: localResult['type'],
                merchant: localResult['merchant'],
                date: msg.date,
                category: localResult['category'],
                originalSmsId: msg.id,
              );
              await repository.addExpense(expense);
              await repository.markSmsAsParsed(msg.id);
              addedExpenses.add(expense);
            } else {
              // Succeeded to process (even if ignored). Mark parsed.
              await repository.markSmsAsParsed(msg.id);
            }
          }
        } else {
          // If no Gemini key exists, force a fallback on the local regex parser results
          if (localResult != null && localResult['amount'] > 0) {
            final expense = Expense(
              id: DateTime.now().millisecondsSinceEpoch.toString() + '_' + msg.id,
              amount: localResult['amount'],
              type: localResult['type'],
              merchant: localResult['merchant'],
              date: msg.date,
              category: localResult['category'],
              originalSmsId: msg.id,
            );
            await repository.addExpense(expense);
            await repository.markSmsAsParsed(msg.id);
            addedExpenses.add(expense);
          } else {
            // Non-transactional alert: mark parsed to avoid checking it again
            await repository.markSmsAsParsed(msg.id);
          }
        }
      }
    } catch (e) {
      debugPrint('SyncService runAutoSync failed: $e');
    }

    return SyncResult(
      scanned: scannedCount,
      synced: addedExpenses.length,
      skippedRateLimit: skippedRateLimit,
      addedExpenses: addedExpenses,
    );
  }
}
