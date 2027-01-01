import 'package:flutter/material.dart';
import '../models/sms_message.dart';
import '../models/expense.dart';
import '../repositories/expense_repository.dart';
import '../services/sms_service.dart';
import '../services/ai_service.dart';
import '../services/sync_service.dart';

class SmsSyncView extends StatefulWidget {
  final ExpenseRepository repository;
  final VoidCallback onNavigateToSettings;

  const SmsSyncView({
    super.key,
    required this.repository,
    required this.onNavigateToSettings,
  });

  @override
  State<SmsSyncView> createState() => _SmsSyncViewState();
}

class _SmsSyncViewState extends State<SmsSyncView> {
  final SmsService _smsService = SmsService();
  final AiService _aiService = AiService();

  List<SMSMessageModel> _messages = [];
  List<String> _parsedSmsIds = [];
  bool _isLoading = false;
  bool _hasPermission = false;
  String _apiKey = '';

  // Track loading state per message id
  final Map<String, bool> _processingMessages = {};

  @override
  void initState() {
    super.initState();
    _checkPermissionsAndLoad();
  }

  @override
  void dispose() {
    _smsService.dispose();
    super.dispose();
  }

  Future<void> _checkPermissionsAndLoad() async {
    setState(() => _isLoading = true);
    final hasPerm = await _smsService.hasPermissions();
    final key = await widget.repository.getGeminiApiKey();
    final parsedIds = await widget.repository.getParsedSmsIds();

    setState(() {
      _hasPermission = hasPerm;
      _apiKey = key;
      _parsedSmsIds = parsedIds;
    });

    if (hasPerm) {
      await _loadSmsMessages();
    } else {
      // Fallback/Mock load when permission is absent (for desktop/emulator testing)
      final mockMessages = await _smsService.getRecentTransactions();
      setState(() {
        _messages = mockMessages;
        _isLoading = false;
      });
    }
  }

  Future<void> _requestPermission() async {
    final granted = await _smsService.requestPermissions();
    setState(() {
      _hasPermission = granted;
    });
    if (granted) {
      await _loadSmsMessages();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Permission denied. Using simulated transaction logs.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _loadSmsMessages() async {
    setState(() => _isLoading = true);
    final msgs = await _smsService.getRecentTransactions();
    if (mounted) {
      setState(() {
        _messages = msgs;
        _isLoading = false;
      });
    }
  }

  Future<void> _syncTodayMessages() async {
    setState(() => _isLoading = true);
    final syncService = SyncService(repository: widget.repository);
    final result = await syncService.syncTodayMessages();
    final parsedIds = await widget.repository.getParsedSmsIds();
    final msgs = await _smsService.getRecentTransactions();

    if (mounted) {
      setState(() {
        _parsedSmsIds = parsedIds;
        _messages = msgs;
        _isLoading = false;
      });

      final msg = result.synced > 0
          ? 'Synced ${result.synced} transaction(s) from today\'s SMS.'
          : 'Today\'s SMS alerts are up to date!';

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                result.synced > 0
                    ? Icons.check_circle_rounded
                    : Icons.info_outline_rounded,
                color: Colors.white,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  msg,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor:
              result.synced > 0 ? const Color(0xFF059669) : const Color(0xFF1F2937),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: result.synced > 0
                  ? const Color(0xFF10B981)
                  : const Color(0xFF374151),
            ),
          ),
        ),
      );
    }
  }

  Future<void> _extractMessage(SMSMessageModel msg) async {
    if (_apiKey.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please configure your Gemini API Key in Settings first!'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() {
      _processingMessages[msg.id] = true;
    });

    final extraction = await _aiService.parseTransactionSMS(msg.body, _apiKey);

    setState(() {
      _processingMessages[msg.id] = false;
    });

    if (extraction != null) {
      final updatedMsg = msg.copyWith(
        isParsed: true,
        parsedAmount: (extraction['amount'] as num?)?.toDouble() ?? 0.0,
        parsedType: extraction['type'] as String? ?? 'debit',
        parsedMerchant: extraction['merchant'] as String? ?? 'Unknown Merchant',
      );

      // Update in our list
      setState(() {
        final index = _messages.indexWhere((m) => m.id == msg.id);
        if (index != -1) {
          _messages[index] = updatedMsg;
        }
      });
    } else {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Failed to extract parameters. Please verify raw SMS string or Gemini API key.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Future<void> _approveMessage(SMSMessageModel msg) async {
    if (msg.parsedAmount == null || msg.parsedMerchant == null) return;

    final expense = Expense(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      amount: msg.parsedAmount!,
      type: msg.parsedType ?? 'debit',
      merchant: msg.parsedMerchant!,
      date: msg.date,
      category: 'Others', // Will extract category in the future or default
      originalSmsId: msg.id,
    );

    // Save Expense
    await widget.repository.addExpense(expense);

    // Mark SMS ID as parsed
    await widget.repository.markSmsAsParsed(msg.id);

    setState(() {
      _parsedSmsIds.add(msg.id);
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(
                Icons.check_circle_rounded,
                color: Colors.white,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Approved: ₹${msg.parsedAmount} added for ${msg.parsedMerchant}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: const Color(0xFF059669),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    }
  }

  void _simulateIncomingSms() {
    final now = DateTime.now();
    final simulatedText = 'Sent Rs.269.00\nFrom HDFC Bank A/C *7876\nTo GOVIND KUSHWAHA\nOn ${now.day}/${now.month}/26\nRef 656823801309';
    
    final newMsg = SMSMessageModel(
      id: 'simulated_${now.millisecondsSinceEpoch}',
      sender: 'VM-HDFCBK',
      body: simulatedText,
      date: now,
    );

    setState(() {
      _messages.insert(0, newMsg);
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Row(
          children: [
            Icon(Icons.flash_on_rounded, color: Color(0xFF38BDF8), size: 20),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Incoming SMS simulated!',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF1F2937),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0xFF3B82F6)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'SMS Scraper',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Extract expenses from banking SMS alerts',
                        style: TextStyle(color: Colors.grey, fontSize: 14),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.flash_on_rounded, color: Color(0xFF38BDF8)),
                  tooltip: 'Simulate SMS',
                  onPressed: _simulateIncomingSms,
                ),
              ],
            ),
            const SizedBox(height: 24),

            // Permission Banner Card
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              decoration: BoxDecoration(
                color: const Color(0xFF1E222B),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _hasPermission ? Colors.green.withAlpha(80) : Colors.amber.withAlpha(80),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    _hasPermission ? Icons.check_circle : Icons.warning_rounded,
                    color: _hasPermission ? Colors.green : Colors.amber,
                    size: 24,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _hasPermission ? 'Permissions Authorized' : 'Permission Required',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _hasPermission
                              ? 'App is scanning your local Android SMS inbox.'
                              : 'Grant permissions to scan banking alert texts locally.',
                          style: TextStyle(color: Colors.grey[400], fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  if (!_hasPermission)
                    TextButton(
                      onPressed: _requestPermission,
                      style: TextButton.styleFrom(
                        foregroundColor: const Color(0xFF38BDF8),
                      ),
                      child: const Text('Grant'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 28),

            // List Header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Transactional SMS Feed',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 4),
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: _syncTodayMessages,
                      icon: const Icon(
                        Icons.today_rounded,
                        size: 16,
                        color: Color(0xFF38BDF8),
                      ),
                      label: const Text(
                        'Sync Today',
                        style: TextStyle(color: Color(0xFF38BDF8), fontSize: 12),
                      ),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                    const SizedBox(width: 2),
                    IconButton(
                      onPressed: _loadSmsMessages,
                      icon: const Icon(
                        Icons.refresh_rounded,
                        color: Colors.white70,
                        size: 20,
                      ),
                      tooltip: 'Refresh Feed',
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Feed Contents
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator(color: Color(0xFF3B82F6)))
                  : _messages.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.mark_email_unread_rounded, color: Colors.grey[800], size: 48),
                              const SizedBox(height: 12),
                              Text(
                                'No matching banking SMS found',
                                style: TextStyle(color: Colors.grey[600], fontSize: 14),
                              ),
                            ],
                          ),
                        )
                      : ListView.separated(
                          itemCount: _messages.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 16),
                          itemBuilder: (context, index) {
                            final msg = _messages[index];
                            final isParsed = msg.isParsed;
                            final isApproved = _parsedSmsIds.contains(msg.id);
                            final isProcessing = _processingMessages[msg.id] ?? false;

                            return Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1E222B),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isApproved
                                      ? Colors.green.withAlpha(50)
                                      : isParsed
                                          ? const Color(0xFF3B82F6).withAlpha(50)
                                          : Colors.grey[900]!,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.message_rounded,
                                            color: Colors.grey[400],
                                            size: 16,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            msg.sender,
                                            style: const TextStyle(
                                              color: Colors.white,
                                              fontSize: 14,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                      Text(
                                        '${msg.date.day}/${msg.date.month} ${msg.date.hour}:${msg.date.minute.toString().padLeft(2, '0')}',
                                        style: TextStyle(color: Colors.grey[600], fontSize: 11),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    msg.body,
                                    style: TextStyle(color: Colors.grey[300], fontSize: 13, height: 1.3),
                                  ),
                                  const SizedBox(height: 14),
                                  
                                  // Action Bar
                                  if (isApproved)
                                    Row(
                                      children: [
                                        const Icon(Icons.check_circle_outline_rounded, color: Colors.green, size: 18),
                                        const SizedBox(width: 6),
                                        const Text(
                                          'Approved into Ledger',
                                          style: TextStyle(color: Colors.green, fontSize: 13, fontWeight: FontWeight.bold),
                                        ),
                                        const Spacer(),
                                        Text(
                                          '₹${msg.parsedAmount?.toStringAsFixed(2)}',
                                          style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                                        ),
                                      ],
                                    )
                                  else if (isParsed)
                                    Column(
                                      children: [
                                        Divider(color: Colors.grey[800], height: 20),
                                        Row(
                                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                          children: [
                                            Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                const Text(
                                                  'Gemini Extraction:',
                                                  style: TextStyle(color: Color(0xFF38BDF8), fontSize: 11, fontWeight: FontWeight.bold),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  '${msg.parsedMerchant} (${msg.parsedType?.toUpperCase()})',
                                                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
                                                ),
                                              ],
                                            ),
                                            Row(
                                              children: [
                                                Text(
                                                  '₹${msg.parsedAmount?.toStringAsFixed(2)}',
                                                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold),
                                                ),
                                                const SizedBox(width: 12),
                                                ElevatedButton(
                                                  onPressed: () => _approveMessage(msg),
                                                  style: ElevatedButton.styleFrom(
                                                    backgroundColor: Colors.green[600],
                                                    foregroundColor: Colors.white,
                                                    shape: RoundedRectangleBorder(
                                                      borderRadius: BorderRadius.circular(8),
                                                    ),
                                                    padding: const EdgeInsets.symmetric(horizontal: 14),
                                                  ),
                                                  child: const Text('Confirm'),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ],
                                    )
                                  else
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        const Text(
                                          'Awaiting AI Parameter Parse',
                                          style: TextStyle(color: Colors.grey, fontSize: 12),
                                        ),
                                        SizedBox(
                                          height: 32,
                                          child: ElevatedButton(
                                            onPressed: isProcessing ? null : () => _extractMessage(msg),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: const Color(0xFF3B82F6),
                                              foregroundColor: Colors.white,
                                              shape: RoundedRectangleBorder(
                                                borderRadius: BorderRadius.circular(8),
                                              ),
                                              padding: const EdgeInsets.symmetric(horizontal: 12),
                                            ),
                                            child: isProcessing
                                                ? const SizedBox(
                                                    width: 14,
                                                    height: 14,
                                                    child: CircularProgressIndicator(
                                                      strokeWidth: 2,
                                                      color: Colors.white,
                                                    ),
                                                  )
                                                : const Text('Extract with Gemini', style: TextStyle(fontSize: 12)),
                                          ),
                                        ),
                                      ],
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}
