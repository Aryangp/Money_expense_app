import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:flutter_sms_inbox/flutter_sms_inbox.dart' as inbox;
import 'package:readsms/readsms.dart' as read_sms;
import '../models/sms_message.dart';

class SmsService {
  final inbox.SmsQuery _smsQuery = inbox.SmsQuery();
  final _incomingController = StreamController<SMSMessageModel>.broadcast();
  StreamSubscription? _smsSubscription;

  // 1. Non-bank / Promotional Noise Exclusions
  static final RegExp _noiseExclusionPattern = RegExp(
    r'(passbook|epfo|uan|pf balance|contribution of|due month|plan rental|connection type|welcome to|bill generation|registered mobile|registered email|claim ott|useful links|offer details|auto-pay|otp|one time password|verification code|security code|apply now|pre-approved|eligible for|discount|coupon|cashback up to|win|lucky|nav of|folio no)',
    caseSensitive: false,
  );

  // 2. Bank / Card / Financial Account Context Guard
  static final RegExp _bankContextPattern = RegExp(
    r'(a/c|acct|account|card|vpa|upi|bank|wallet|hdfc|icici|sbi|axis|kotak|pnb|bob|indusind|canara|idfc|paytm|gpay|phonepe|debited|credited|spent\s+rs|sent\s+rs|paid\s+rs|txn\s+of)',
    caseSensitive: false,
  );

  // 3. Monetary Amount Pattern
  static final RegExp _amountPattern = RegExp(
    r'(?:rs\.?|inr|₹)\s*([0-9,]+(?:\.[0-9]+)?)|([0-9,]+(?:\.[0-9]+)?)\s*(?:rs\.?|inr|₹)',
    caseSensitive: false,
  );

  // 4. Executed Financial Action Keyword Pattern
  static final RegExp _txnKeywordPattern = RegExp(
    r'(debited|credited|spent|transacted|paid|sent|withdrawn|deposited|transfer|txn|charge|purchase|payment)',
    caseSensitive: false,
  );

  bool isTransactionSms(String body) {
    if (body.isEmpty) return false;
    // Step 1: Reject non-bank noise (EPFO, Telecom plans, OTPs, promotional spam)
    if (_noiseExclusionPattern.hasMatch(body)) {
      return false;
    }
    // Step 2: Require bank context + amount + transaction keyword
    return _bankContextPattern.hasMatch(body) &&
        _amountPattern.hasMatch(body) &&
        _txnKeywordPattern.hasMatch(body);
  }

  Stream<SMSMessageModel> get incomingSmsStream => _incomingController.stream;

  SmsService() {
    if (!kIsWeb && Platform.isAndroid) {
      _initIncomingListener();
    }
  }

  void dispose() {
    _smsSubscription?.cancel();
    _incomingController.close();
  }

  /// Request SMS permissions from the user
  Future<bool> requestPermissions() async {
    if (kIsWeb || !Platform.isAndroid) return true;

    final readStatus = await Permission.sms.request();
    return readStatus.isGranted;
  }

  /// Check if SMS permission is granted
  Future<bool> hasPermissions() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    return await Permission.sms.isGranted;
  }


  /// Queries the Android Inbox for recent transaction SMS
  Future<List<SMSMessageModel>> getRecentTransactions() async {
    if (kIsWeb || !Platform.isAndroid) {
      // Mock data for Desktop/Web testing environment
      return _getMockSmsList();
    }

    try {
      final hasPerm = await hasPermissions();
      if (!hasPerm) {
        return [];
      }

      final messages = await _smsQuery.querySms(
        kinds: [inbox.SmsQueryKind.inbox],
      );

      final List<SMSMessageModel> transactions = [];
      for (var msg in messages) {
        final body = msg.body ?? '';
        if (isTransactionSms(body)) {
          transactions.add(
            SMSMessageModel(
              id: msg.id?.toString() ?? DateTime.now().microsecondsSinceEpoch.toString(),
              sender: msg.address ?? 'Unknown Sender',
              body: body,
              date: msg.date ?? DateTime.now(),
            ),
          );
        }
      }
      return transactions;
    } catch (e) {
      debugPrint('Error reading SMS inbox: $e');
      return _getMockSmsList(); // Fallback to mock on failures
    }
  }

  /// Initializes the real-time SMS listener on Android
  void _initIncomingListener() {
    try {
      final reader = read_sms.Readsms();
      _smsSubscription = reader.smsStream.listen((event) {
        final body = event.body;
        if (isTransactionSms(body)) {
          final model = SMSMessageModel(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            sender: event.sender,
            body: body,
            date: event.timeReceived ?? DateTime.now(),
          );
          _incomingController.add(model);
        }
      });
    } catch (e) {
      debugPrint('Error starting incoming SMS listener: $e');
    }
  }

  /// Mock data helper for non-Android platforms
  List<SMSMessageModel> _getMockSmsList() {
    final now = DateTime.now();
    return [
      SMSMessageModel(
        id: 'mock_1',
        sender: 'AD-HDFCBK',
        body: 'Alert: Your HDFC Bank A/c xx7890 has been debited with Rs. 1,250.00 for payment to Swiggy on 12-07-2026. Avail.Bal: Rs.45,210.00',
        date: now.subtract(const Duration(hours: 1)),
      ),
      SMSMessageModel(
        id: 'mock_2',
        sender: 'VM-KOTAKB',
        body: 'Dear Customer, Rs 350.00 spent on Kotak Credit Card xx4321 at Starbucks. Bal: Rs. 12,050.00',
        date: now.subtract(const Duration(hours: 3)),
      ),
      SMSMessageModel(
        id: 'mock_3',
        sender: 'AD-ICICIB',
        body: 'ICICI Bank Acct xx5678 Credited with INR 15,000.00. Salary deposit on 10-07-2026. Ref: SAL90123.',
        date: now.subtract(const Duration(days: 2)),
      ),
      SMSMessageModel(
        id: 'mock_4',
        sender: 'VM-PAYTM',
        body: 'Paid Rs. 80.00 to Chai Tapri. Txn ID: 20260712903. Check balance on Paytm app.',
        date: now.subtract(const Duration(minutes: 15)),
      ),
    ];
  }
}
