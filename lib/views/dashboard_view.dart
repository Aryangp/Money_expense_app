import 'dart:async';
import 'dart:ui';
import 'package:flutter/material.dart';
import '../models/expense.dart';
import '../repositories/expense_repository.dart';
import '../services/ai_service.dart';
import '../services/sync_service.dart';
import '../widgets/donut_chart.dart';
import '../utils/currency_formatter.dart';

enum FilterMode { all, daily, monthly }

class DashboardView extends StatefulWidget {
  final ExpenseRepository repository;
  final VoidCallback onNavigateToSettings;

  const DashboardView({
    super.key,
    required this.repository,
    required this.onNavigateToSettings,
  });

  @override
  State<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<DashboardView>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final AiService _aiService = AiService();
  late SyncService _syncService;
  StreamSubscription? _smsSubscription;

  List<Expense> _expenses = [];
  bool _isLoading = true;
  bool _isSyncingSms = false;
  FilterMode _activeFilter = FilterMode.monthly;
  final Map<String, bool> _expandedGroups = {};
  late String _selectedMonthScope;

  // AI Insights variables
  String _aiInsights = '';
  bool _isGeneratingInsights = false;
  String _apiKey = '';

  late AnimationController _fadeController;
  late Animation<double> _fadeAnimation;

  @override
  void initState() {
    super.initState();
    _selectedMonthScope = _getMonthKey(DateTime.now());
    WidgetsBinding.instance.addObserver(this);
    _syncService = SyncService(repository: widget.repository);

    _fadeController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _fadeAnimation = CurvedAnimation(
      parent: _fadeController,
      curve: Curves.easeIn,
    );

    // Listen to real-time incoming SMS stream
    _smsSubscription = _syncService.smsService.incomingSmsStream.listen((msg) async {
      await _triggerSmsSync();
    });

    _loadData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _smsSubscription?.cancel();
    _fadeController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Auto re-sync when app comes back to foreground
      _loadData(forceSync: true);
    }
  }

  Future<void> _loadData({bool forceSync = true}) async {
    setState(() => _isLoading = true);
    final expenses = await widget.repository.getExpenses();
    final key = await widget.repository.getGeminiApiKey();
    setState(() {
      _expenses = expenses;
      _apiKey = key;
      _isLoading = false;
    });
    _fadeController.forward(from: 0.0);

    if (forceSync) {
      _triggerSmsSync();
    }
  }

  Future<void> _triggerSmsSync() async {
    if (_isSyncingSms) return;
    setState(() {
      _isSyncingSms = true;
    });

    final result = await _syncService.runAutoSync();

    if (result.synced > 0) {
      final updatedExpenses = await widget.repository.getExpenses();
      if (mounted) {
        setState(() {
          _expenses = updatedExpenses;
        });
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
                    'Auto-Sync: Synced ${result.synced} new transaction(s) from SMS.',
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

    if (mounted) {
      setState(() {
        _isSyncingSms = false;
      });
    }
  }

  Future<void> _syncTodayMessages() async {
    if (_isSyncingSms) return;
    setState(() => _isSyncingSms = true);

    final result = await _syncService.syncTodayMessages();

    if (mounted) {
      if (result.synced > 0) {
        final updatedExpenses = await widget.repository.getExpenses();
        setState(() {
          _expenses = updatedExpenses;
        });
      }
      setState(() => _isSyncingSms = false);

      final message = result.synced > 0
          ? 'Synced ${result.synced} new transaction(s) from today\'s SMS.'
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
                  message,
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

  Future<void> _getAiInsights() async {
    if (_apiKey.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.amber, size: 20),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Please set your Gemini API Key in Settings first!',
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
            side: const BorderSide(color: Colors.amber),
          ),
        ),
      );
      return;
    }

    setState(() => _isGeneratingInsights = true);

    final expensesJson = _expenses.map((e) => e.toJson()).toList();
    final insights = await _aiService.generateOptimizations(
      expensesJson,
      _apiKey,
    );

    setState(() {
      _aiInsights = insights;
      _isGeneratingInsights = false;
    });
  }

  Future<void> _rescanFullInbox() async {
    if (_isSyncingSms) return;
    setState(() => _isSyncingSms = true);

    final result = await _syncService.runAutoSync(forceRescan: true);
    final updatedExpenses = await widget.repository.getExpenses();

    if (mounted) {
      setState(() {
        _expenses = updatedExpenses;
        _isSyncingSms = false;
        if (_expenses.isNotEmpty && _filteredExpenses.isEmpty) {
          _selectedMonthScope = _getMonthKey(DateTime.now());
        }
      });

      final message = result.synced > 0
          ? 'Re-scan complete! Extracted ${result.synced} new transaction(s).'
          : 'Re-scan complete! Scanned ${result.scanned} SMS alert(s).';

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
                  message,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          backgroundColor: result.synced > 0
              ? const Color(0xFF059669)
              : const Color(0xFF1F2937),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    }
  }

  List<Expense> get _filteredExpenses {
    return _expenses
        .where((e) => _getMonthKey(e.date) == _selectedMonthScope)
        .toList();
  }

  List<String> get _availableMonthScopes {
    final Set<String> scopes = {};
    final now = DateTime.now();
    scopes.add(_getMonthKey(now));

    for (var exp in _expenses) {
      scopes.add(_getMonthKey(exp.date));
    }
    final list = scopes.toList();

    const monthsList = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    list.sort((a, b) {
      try {
        final splitA = a.split(' ');
        final splitB = b.split(' ');
        final yearA = int.parse(splitA[1]);
        final yearB = int.parse(splitB[1]);
        if (yearA != yearB) {
          return yearB.compareTo(yearA);
        }
        final monthIdxA = monthsList.indexOf(splitA[0]);
        final monthIdxB = monthsList.indexOf(splitB[0]);
        return monthIdxB.compareTo(monthIdxA);
      } catch (e) {
        return b.compareTo(a);
      }
    });
    return list;
  }

  double get _totalIncome {
    return _filteredExpenses
        .where((e) => e.type == 'credit')
        .fold(0.0, (sum, item) => sum + item.amount);
  }

  double get _totalExpense {
    return _filteredExpenses
        .where((e) => e.type == 'debit')
        .fold(0.0, (sum, item) => sum + item.amount);
  }

  double get _netBalance => _totalIncome - _totalExpense;

  Map<String, double> get _categorySpends {
    final Map<String, double> spends = {
      'Food': 0,
      'Bills': 0,
      'Salary': 0,
      'Shopping': 0,
      'Entertainment': 0,
      'Travel': 0,
      'Others': 0,
    };
    for (var exp in _filteredExpenses) {
      if (exp.type == 'debit') {
        String cat = exp.category;
        final matchingKey = spends.keys.firstWhere(
          (k) => k.toLowerCase() == cat.toLowerCase(),
          orElse: () => 'Others',
        );
        spends[matchingKey] = (spends[matchingKey] ?? 0.0) + exp.amount;
      }
    }
    return spends;
  }

  Map<String, Color> get _categoryColors {
    return {
      'Food': _getCategoryColor('Food'),
      'Bills': _getCategoryColor('Bills'),
      'Salary': _getCategoryColor('Salary'),
      'Shopping': _getCategoryColor('Shopping'),
      'Entertainment': _getCategoryColor('Entertainment'),
      'Travel': _getCategoryColor('Travel'),
      'Others': _getCategoryColor('Others'),
    };
  }

  // Format DateTime to daily key: YYYY-MM-DD
  String _getDayKey(DateTime date) {
    return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
  }

  // Format DateTime to monthly key: Month YYYY
  String _getMonthKey(DateTime date) {
    const months = [
      'January',
      'February',
      'March',
      'April',
      'May',
      'June',
      'July',
      'August',
      'September',
      'October',
      'November',
      'December',
    ];
    return '${months[date.month - 1]} ${date.year}';
  }

  String _formatDate(DateTime date) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final dateStr = '${date.day} ${months[date.month - 1]} ${date.year}';

    // Check if time is available
    if (date.hour != 0 || date.minute != 0) {
      final hour = date.hour > 12
          ? date.hour - 12
          : (date.hour == 0 ? 12 : date.hour);
      final amPm = date.hour >= 12 ? 'PM' : 'AM';
      final minStr = date.minute.toString().padLeft(2, '0');
      return '$dateStr, $hour:$minStr $amPm';
    }
    return dateStr;
  }

  // Group by Day
  Map<String, List<Expense>> get _groupedByDay {
    final Map<String, List<Expense>> groups = {};
    for (var exp in _filteredExpenses) {
      final key = _getDayKey(exp.date);
      if (!groups.containsKey(key)) {
        groups[key] = [];
      }
      groups[key]!.add(exp);
    }
    // Sort keys descending
    final sortedKeys = groups.keys.toList()..sort((a, b) => b.compareTo(a));
    final Map<String, List<Expense>> sortedGroups = {};
    for (var key in sortedKeys) {
      sortedGroups[key] = groups[key]!;
    }
    return sortedGroups;
  }

  // Group by Month
  Map<String, List<Expense>> get _groupedByMonth {
    final Map<String, List<Expense>> groups = {};
    for (var exp in _filteredExpenses) {
      final key = _getMonthKey(exp.date);
      if (!groups.containsKey(key)) {
        groups[key] = [];
      }
      groups[key]!.add(exp);
    }
    // Sort by representative date descending
    final sortedKeys = groups.keys.toList()
      ..sort((a, b) {
        final dateA = groups[a]!.first.date;
        final dateB = groups[b]!.first.date;
        return dateB.compareTo(dateA);
      });
    final Map<String, List<Expense>> sortedGroups = {};
    for (var key in sortedKeys) {
      sortedGroups[key] = groups[key]!;
    }
    return sortedGroups;
  }

  // Pretty print day labels
  String _getDayLabel(String key) {
    try {
      final date = DateTime.parse(key);
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final yesterday = today.subtract(const Duration(days: 1));
      final compareDate = DateTime(date.year, date.month, date.day);

      if (compareDate == today) {
        return 'Today';
      } else if (compareDate == yesterday) {
        return 'Yesterday';
      } else {
        const months = [
          'Jan',
          'Feb',
          'Mar',
          'Apr',
          'May',
          'Jun',
          'Jul',
          'Aug',
          'Sep',
          'Oct',
          'Nov',
          'Dec',
        ];
        return '${date.day} ${months[date.month - 1]} ${date.year}';
      }
    } catch (e) {
      return key;
    }
  }

  Widget _buildFilterTab(FilterMode mode, String label) {
    final isSelected = _activeFilter == mode;
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _activeFilter = mode;
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFF3B82F6) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: const Color(0xFF3B82F6).withAlpha(60),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : [],
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: isSelected ? Colors.white : Colors.grey[400],
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                fontSize: 13,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _showMonthScopePicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E222B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final scopes = _availableMonthScopes;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Select Spend Period',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Filter balance metrics and breakdown charts',
                  style: TextStyle(color: Colors.grey[500], fontSize: 13),
                ),
                const SizedBox(height: 20),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.4,
                  ),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: scopes.length,
                    itemBuilder: (context, index) {
                      final scope = scopes[index];
                      final isSelected = scope == _selectedMonthScope;

                      return ListTile(
                        onTap: () {
                          setState(() {
                            _selectedMonthScope = scope;
                          });
                          Navigator.pop(context);
                        },
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        leading: Icon(
                          Icons.calendar_month_rounded,
                          color: isSelected
                              ? const Color.fromARGB(255, 131, 213, 248)
                              : Colors.white60,
                        ),
                        title: Text(
                          scope,
                          style: TextStyle(
                            color: isSelected ? Colors.white : Colors.grey[300],
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                        ),
                        trailing: isSelected
                            ? const Icon(
                                Icons.check_circle_rounded,
                                color: Color(0xFF38BDF8),
                              )
                            : null,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showChangeCategorySheet(Expense item) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E222B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final categories = [
          'Food',
          'Bills',
          'Salary',
          'Shopping',
          'Entertainment',
          'Travel',
          'Others',
        ];
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Change Category',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Assign category for payment to "${item.merchant}"',
                  style: TextStyle(color: Colors.grey[500], fontSize: 13),
                ),
                const SizedBox(height: 20),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    childAspectRatio: 1.1,
                  ),
                  itemCount: categories.length,
                  itemBuilder: (context, index) {
                    final cat = categories[index];
                    final isSelected =
                        item.category.toLowerCase() == cat.toLowerCase();
                    final catColor = _getCategoryColor(cat);
                    final catIcon = _getCategoryIcon(cat);

                    return InkWell(
                      onTap: () async {
                        final updatedItem = Expense(
                          id: item.id,
                          amount: item.amount,
                          type: item.type,
                          merchant: item.merchant,
                          date: item.date,
                          category: cat,
                          originalSmsId: item.originalSmsId,
                        );

                        await widget.repository.updateExpense(updatedItem);

                        setState(() {
                          final localIdx = _expenses.indexWhere(
                            (e) => e.id == item.id,
                          );
                          if (localIdx != -1) {
                            _expenses[localIdx] = updatedItem;
                          }
                        });

                        Navigator.pop(context);
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        decoration: BoxDecoration(
                          color: isSelected
                              ? catColor.withAlpha(40)
                              : Colors.white.withAlpha(10),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isSelected
                                ? catColor
                                : Colors.white.withAlpha(20),
                            width: 1.5,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              catIcon,
                              color: isSelected ? catColor : Colors.white70,
                              size: 24,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              cat,
                              style: TextStyle(
                                color: isSelected
                                    ? Colors.white
                                    : Colors.grey[400],
                                fontSize: 12,
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showAddExpenseSheet() {
    final formKey = GlobalKey<FormState>();
    String merchant = '';
    double amount = 0;
    String type = 'debit';
    String category = 'Food';
    DateTime selectedDate = DateTime.now();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF1E222B),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
                left: 24,
                right: 24,
                top: 24,
              ),
              child: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Add Transaction',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close, color: Colors.grey),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Type Switcher (Debit / Credit)
                      Row(
                        children: [
                          Expanded(
                            child: ChoiceChip(
                              label: const Center(
                                child: Text('Expense (Debit)'),
                              ),
                              selected: type == 'debit',
                              selectedColor: Colors.red.withAlpha(50),
                              labelStyle: TextStyle(
                                color: type == 'debit'
                                    ? Colors.redAccent
                                    : Colors.grey,
                                fontWeight: FontWeight.bold,
                              ),
                              side: BorderSide(
                                color: type == 'debit'
                                    ? Colors.redAccent
                                    : Colors.grey[800]!,
                              ),
                              onSelected: (val) {
                                if (val) setSheetState(() => type = 'debit');
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ChoiceChip(
                              label: const Center(
                                child: Text('Income (Credit)'),
                              ),
                              selected: type == 'credit',
                              selectedColor: Colors.green.withAlpha(50),
                              labelStyle: TextStyle(
                                color: type == 'credit'
                                    ? Colors.green
                                    : Colors.grey,
                                fontWeight: FontWeight.bold,
                              ),
                              side: BorderSide(
                                color: type == 'credit'
                                    ? Colors.green
                                    : Colors.grey[800]!,
                              ),
                              onSelected: (val) {
                                if (val) setSheetState(() => type = 'credit');
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),

                      // Merchant Input
                      TextFormField(
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'Merchant / Description',
                          labelStyle: TextStyle(color: Colors.grey[400]),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: Colors.grey[800]!),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: Color(0xFF3B82F6),
                            ),
                          ),
                        ),
                        validator: (value) => value == null || value.isEmpty
                            ? 'Please enter a merchant'
                            : null,
                        onSaved: (val) => merchant = val ?? '',
                      ),
                      const SizedBox(height: 16),

                      // Amount Input
                      TextFormField(
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'Amount (INR)',
                          labelStyle: TextStyle(color: Colors.grey[400]),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: Colors.grey[800]!),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: Color(0xFF3B82F6),
                            ),
                          ),
                        ),
                        validator: (value) {
                          if (value == null || value.isEmpty)
                            return 'Please enter an amount';
                          if (double.tryParse(value) == null)
                            return 'Please enter a valid number';
                          return null;
                        },
                        onSaved: (val) => amount = double.parse(val ?? '0'),
                      ),
                      const SizedBox(height: 16),

                      // Category Dropdown
                      DropdownButtonFormField<String>(
                        dropdownColor: const Color(0xFF1E222B),
                        value: category,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          labelText: 'Category',
                          labelStyle: TextStyle(color: Colors.grey[400]),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide(color: Colors.grey[800]!),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: Color(0xFF3B82F6),
                            ),
                          ),
                        ),
                        items:
                            [
                                  'Food',
                                  'Bills',
                                  'Salary',
                                  'Shopping',
                                  'Entertainment',
                                  'Travel',
                                  'Others',
                                ]
                                .map(
                                  (cat) => DropdownMenuItem(
                                    value: cat,
                                    child: Text(cat),
                                  ),
                                )
                                .toList(),
                        onChanged: (val) {
                          if (val != null) setSheetState(() => category = val);
                        },
                      ),
                      const SizedBox(height: 24),

                      // Save Button
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: ElevatedButton(
                          onPressed: () async {
                            if (formKey.currentState?.validate() ?? false) {
                              formKey.currentState?.save();
                              final expense = Expense(
                                id: DateTime.now().millisecondsSinceEpoch
                                    .toString(),
                                amount: amount,
                                type: type,
                                merchant: merchant,
                                date: selectedDate,
                                category: category,
                              );
                              await widget.repository.addExpense(expense);
                              Navigator.pop(ctx);
                              _loadData();
                            }
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF3B82F6),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            'Save Transaction',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildExpenseCard(Expense item, VoidCallback onDismissed) {
    final isDebit = item.type == 'debit';
    final catColor = _getCategoryColor(item.category);

    return Dismissible(
      key: Key(item.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        decoration: BoxDecoration(
          color: Colors.red[900],
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Icon(Icons.delete_sweep_rounded, color: Colors.white),
      ),
      onDismissed: (direction) => onDismissed(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white.withAlpha(12),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.white.withAlpha(20), width: 1.0),
        ),
        child: Row(
          children: [
            GestureDetector(
              onTap: () => _showChangeCategorySheet(item),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: catColor.withAlpha(30),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  _getCategoryIcon(item.category),
                  color: catColor,
                  size: 22,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.merchant,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${item.category} • ${_formatDate(item.date)}',
                    style: TextStyle(color: Colors.grey[500], fontSize: 12),
                  ),
                ],
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${isDebit ? '-' : '+'} ${formatRupees(item.amount)}',
                  // Indian comma formatting (e.g. ₹1,25,000.00)
                  style: TextStyle(
                    color: isDebit ? const Color(0xFFF87171) : Colors.green,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAllList() {
    final filtered = _filteredExpenses;
    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: filtered.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final item = filtered[index];
        return _buildExpenseCard(item, () async {
          await widget.repository.deleteExpense(item.id);
          setState(() {
            _expenses.removeWhere((e) => e.id == item.id);
          });
        });
      },
    );
  }

  Widget _buildDailyList() {
    final dayGroups = _groupedByDay;
    if (dayGroups.isEmpty) return const SizedBox();

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: dayGroups.length,
      separatorBuilder: (_, __) => const SizedBox(height: 16),
      itemBuilder: (context, index) {
        final dayKey = dayGroups.keys.elementAt(index);
        final dayExpenses = dayGroups[dayKey]!;

        final daySpent = dayExpenses
            .where((e) => e.type == 'debit')
            .fold(0.0, (sum, e) => sum + e.amount);
        final dayReceived = dayExpenses
            .where((e) => e.type == 'credit')
            .fold(0.0, (sum, e) => sum + e.amount);

        final isExpanded = _expandedGroups[dayKey] ?? true;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () {
                setState(() {
                  _expandedGroups[dayKey] = !isExpanded;
                });
              },
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: Colors.white.withAlpha(15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white.withAlpha(20)),
                ),
                child: Row(
                  children: [
                    Icon(
                      isExpanded
                          ? Icons.expand_more_rounded
                          : Icons.chevron_right_rounded,
                      color: Colors.grey[500],
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _getDayLabel(dayKey),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    if (dayReceived > 0) ...[
                      Text(
                        '+${formatRupees(dayReceived, showDecimals: false)}',
                        // Indian comma formatted daily income
                        style: const TextStyle(
                          color: Colors.green,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (daySpent > 0) const SizedBox(width: 8),
                    ],
                    if (daySpent > 0)
                      Text(
                        '-${formatRupees(daySpent, showDecimals: false)}',
                        // Indian comma formatted daily spend
                        style: const TextStyle(
                          color: Color(0xFFF87171),
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (isExpanded) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: 8.0),
                child: ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: dayExpenses.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, idx) {
                    final item = dayExpenses[idx];
                    return _buildExpenseCard(item, () async {
                      await widget.repository.deleteExpense(item.id);
                      _loadData(forceSync: false);
                    });
                  },
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildMonthlyList() {
    final monthGroups = _groupedByMonth;
    if (monthGroups.isEmpty) return const SizedBox();

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: monthGroups.length,
      separatorBuilder: (_, __) => const SizedBox(height: 20),
      itemBuilder: (context, index) {
        final monthKey = monthGroups.keys.elementAt(index);
        final monthExpenses = monthGroups[monthKey]!;

        final monthSpent = monthExpenses
            .where((e) => e.type == 'debit')
            .fold(0.0, (sum, e) => sum + e.amount);
        final monthReceived = monthExpenses
            .where((e) => e.type == 'credit')
            .fold(0.0, (sum, e) => sum + e.amount);

        final isExpanded = _expandedGroups[monthKey] ?? false;

        return Container(
          decoration: BoxDecoration(
            color: Colors.white.withAlpha(12),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withAlpha(20)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: () {
                  setState(() {
                    _expandedGroups[monthKey] = !isExpanded;
                  });
                },
                borderRadius: const BorderRadius.all(Radius.circular(20)),
                child: Padding(
                  padding: const EdgeInsets.all(18.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            monthKey,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Icon(
                            isExpanded
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            color: Colors.grey[400],
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                vertical: 8,
                                horizontal: 12,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.green.withAlpha(20),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Total Inflow',
                                    style: TextStyle(
                                      color: Colors.grey,
                                      fontSize: 10,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    formatRupees(monthReceived),
                                    style: const TextStyle(
                                      color: Colors.green,
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                vertical: 8,
                                horizontal: 12,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.red.withAlpha(20),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Total Outflow',
                                    style: TextStyle(
                                      color: Colors.grey,
                                      fontSize: 10,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    formatRupees(monthSpent),
                                    style: const TextStyle(
                                      color: Color(0xFFF87171),
                                      fontSize: 13,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              if (isExpanded) ...[
                Divider(color: Colors.grey[900], height: 1),
                Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: monthExpenses.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, idx) {
                      final item = monthExpenses[idx];
                      return _buildExpenseCard(item, () async {
                        await widget.repository.deleteExpense(item.id);
                        _loadData(forceSync: false);
                      });
                    },
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  IconData _getCategoryIcon(String category) {
    switch (category.toLowerCase()) {
      case 'food':
        return Icons.fastfood_rounded;
      case 'bills':
        return Icons.receipt_rounded;
      case 'salary':
        return Icons.monetization_on_rounded;
      case 'shopping':
        return Icons.shopping_bag_rounded;
      case 'entertainment':
        return Icons.movie_creation_rounded;
      case 'travel':
        return Icons.directions_car_rounded;
      default:
        return Icons.payment_rounded;
    }
  }

  Color _getCategoryColor(String category) {
    switch (category.toLowerCase()) {
      case 'food':
        return Colors.orangeAccent;
      case 'bills':
        return Colors.blueAccent;
      case 'salary':
        return Colors.green;
      case 'shopping':
        return Colors.pinkAccent;
      case 'entertainment':
        return Colors.redAccent;
      case 'travel':
        return Colors.cyanAccent;
      default:
        return Colors.indigoAccent;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFF3B82F6)),
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: FadeTransition(
        opacity: _fadeAnimation,
        child: RefreshIndicator(
          onRefresh: () => _loadData(forceSync: true),
          color: const Color.fromARGB(255, 98, 195, 246),
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(24.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Expense Tracker',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 26,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  _isSyncingSms
                                      ? 'Syncing SMS alerts...'
                                      : 'Privacy-focused & Local ledger',
                                  style: TextStyle(
                                    color: _isSyncingSms
                                        ? const Color.fromARGB(255, 136, 218, 253)
                                        : Colors.grey,
                                    fontSize: 13,
                                    fontWeight: _isSyncingSms
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              if (_isSyncingSms) ...[
                                const SizedBox(width: 6),
                                const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Color.fromARGB(255, 132, 208, 252),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Row(
                      children: [
                        Material(
                          color: const Color(0xFF1E222B),
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            onTap: _isSyncingSms ? null : _syncTodayMessages,
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Colors.white.withAlpha(25),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.today_rounded,
                                    color: _isSyncingSms
                                        ? const Color(0xFF38BDF8)
                                        : const Color.fromARGB(
                                            255,
                                            140,
                                            217,
                                            255,
                                          ),
                                    size: 18,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    _isSyncingSms ? 'Syncing...' : 'Sync Today',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          icon: const Icon(
                            Icons.add_circle,
                            color: Color(0xFF38BDF8),
                            size: 36,
                          ),
                          onPressed: _showAddExpenseSheet,
                          tooltip: 'Add Manual Expense',
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 28),

                // Balance Card
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        const Color(0xFF1E40AF).withAlpha(180),
                        const Color(0xFF06B6D4).withAlpha(180),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: Colors.white.withAlpha(50),
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF1E40AF).withAlpha(60),
                        blurRadius: 24,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Monthly Balance ($_selectedMonthScope)',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          GestureDetector(
                            onTap: _showMonthScopePicker,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withAlpha(35),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Colors.white.withAlpha(30),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.calendar_month_rounded,
                                    color: Colors.white,
                                    size: 12,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    _selectedMonthScope,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        formatRupees(_netBalance),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(
                                  children: [
                                    Icon(
                                      Icons.arrow_upward_rounded,
                                      color: Colors.greenAccent,
                                      size: 16,
                                    ),
                                    SizedBox(width: 4),
                                    Text(
                                      'Income',
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  formatRupees(_totalIncome),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            height: 36,
                            width: 1,
                            color: Colors.white24,
                          ),
                          const SizedBox(width: 24),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Row(
                                  children: [
                                    Icon(
                                      Icons.arrow_downward_rounded,
                                      color: Color(0xFFF87171),
                                      size: 16,
                                    ),
                                    SizedBox(width: 4),
                                    Text(
                                      'Expense',
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  formatRupees(_totalExpense),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),

                // Category Spends breakdown
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(12),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withAlpha(20),
                          width: 1.0,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.analytics_rounded,
                                color: Color(0xFF38BDF8),
                                size: 22,
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Category Spends',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 20),
                          DonutChart(
                            categorySpends: _categorySpends,
                            categoryColors: _categoryColors,
                            totalSpend: _totalExpense,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 32),

                // AI Optimizations
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
                    child: Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(12),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withAlpha(20),
                          width: 1.0,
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
                                  const Icon(
                                    Icons.auto_awesome,
                                    color: Color(0xFF38BDF8),
                                    size: 22,
                                  ),
                                  const SizedBox(width: 8),
                                  const Text(
                                    'AI Optimizations',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              if (_apiKey.isNotEmpty)
                                TextButton.icon(
                                  onPressed: _isGeneratingInsights
                                      ? null
                                      : _getAiInsights,
                                  icon: _isGeneratingInsights
                                      ? const SizedBox(
                                          width: 12,
                                          height: 12,
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Color(0xFF38BDF8),
                                          ),
                                        )
                                      : const Icon(
                                          Icons.refresh,
                                          size: 16,
                                          color: Color(0xFF38BDF8),
                                        ),
                                  label: Text(
                                    _isGeneratingInsights
                                        ? 'Generating...'
                                        : 'Analyze',
                                    style: const TextStyle(
                                      color: Color(0xFF38BDF8),
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (_apiKey.isEmpty)
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Configure Gemini key in Settings to view AI suggestions.',
                                    style: TextStyle(
                                      color: Colors.grey[500],
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: widget.onNavigateToSettings,
                                  child: const Text(
                                    'Setup',
                                    style: TextStyle(color: Color(0xFF38BDF8)),
                                  ),
                                ),
                              ],
                            )
                          else if (_aiInsights.isEmpty &&
                              !_isGeneratingInsights)
                            Text(
                              'Tap "Analyze" to run Gemini budget optimizations on your local transactions list.',
                              style: TextStyle(
                                color: Colors.grey[400],
                                fontSize: 13,
                                height: 1.4,
                              ),
                            )
                          else if (_isGeneratingInsights)
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16.0,
                                ),
                                child: Column(
                                  children: [
                                    const CircularProgressIndicator(
                                      color: Color(0xFF3B82F6),
                                    ),
                                    const SizedBox(height: 12),
                                    Text(
                                      'Gemini is scanning transaction metrics locally...',
                                      style: TextStyle(
                                        color: Colors.grey[500],
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          else
                            Text(
                              _aiInsights,
                              style: TextStyle(
                                color: Colors.grey[300],
                                fontSize: 14,
                                height: 1.5,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 32),

                // Segment Filter Selector
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(12),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.white.withAlpha(20),
                          width: 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          _buildFilterTab(FilterMode.daily, 'Daily'),
                          _buildFilterTab(FilterMode.monthly, 'Monthly'),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 32),

                // Transactions Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Transactions Feed',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '${_filteredExpenses.length} logs',
                      style: TextStyle(color: Colors.grey[500], fontSize: 13),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Feed List
                if (_expenses.isEmpty)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40.0),
                      child: Column(
                        children: [
                          Icon(
                            Icons.payment_rounded,
                            color: Colors.grey[700],
                            size: 48,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No transactions logged yet',
                            style: TextStyle(
                              color: Colors.grey[400],
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            onPressed: _isSyncingSms ? null : _rescanFullInbox,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF3B82F6),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 22,
                                vertical: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            icon: _isSyncingSms
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.sync_rounded, size: 18),
                            label: Text(
                              _isSyncingSms
                                  ? 'Scanning Inbox...'
                                  : 'Re-scan SMS Inbox',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (_filteredExpenses.isEmpty)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40.0),
                      child: Column(
                        children: [
                          Icon(
                            Icons.filter_list_off_rounded,
                            color: Colors.grey[700],
                            size: 48,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No transactions in $_selectedMonthScope',
                            style: TextStyle(
                              color: Colors.grey[400],
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            onPressed:
                                _isSyncingSms ? null : _rescanFullInbox,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF3B82F6),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 22,
                                vertical: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                            ),
                            icon: _isSyncingSms
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(Icons.sync_rounded, size: 18),
                            label: Text(
                              _isSyncingSms
                                  ? 'Scanning Inbox...'
                                  : 'Re-scan SMS Inbox',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else ...[
                  if (_activeFilter == FilterMode.daily)
                    _buildDailyList()
                  else
                    _buildMonthlyList(),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
