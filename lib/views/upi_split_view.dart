import 'package:flutter/material.dart';
import '../models/expense.dart';
import '../repositories/expense_repository.dart';
import '../services/upi_service.dart';
import '../utils/currency_formatter.dart';

class UpiSplitView extends StatefulWidget {
  final ExpenseRepository repository;
  const UpiSplitView({super.key, required this.repository});

  @override
  State<UpiSplitView> createState() => _UpiSplitViewState();
}

class _UpiSplitViewState extends State<UpiSplitView> {
  final UpiService _upiService = UpiService();
  final _formKey = GlobalKey<FormState>();

  List<Expense> _expenses = [];
  Expense? _selectedExpense;

  final TextEditingController _friendNameController = TextEditingController();
  final TextEditingController _friendUpiController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();

  bool _isLoading = true;
  String _generatedLink = '';

  @override
  void initState() {
    super.initState();
    _loadExpenses();
  }

  @override
  void dispose() {
    _friendNameController.dispose();
    _friendUpiController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _loadExpenses() async {
    setState(() => _isLoading = true);
    final list = await widget.repository.getExpenses();
    // Only filter debits (expenses) for bill splitting
    final debits = list.where((e) => e.type == 'debit').toList();
    setState(() {
      _expenses = debits;
      _isLoading = false;
    });
  }

  void _onExpenseSelected(Expense? val) {
    setState(() {
      _selectedExpense = val;
      if (val != null) {
        // Default split is 50% of the total amount
        final half = val.amount / 2;
        _amountController.text = half.toStringAsFixed(2);
        _updateGeneratedLink();
      }
    });
  }

  void _updateGeneratedLink() {
    final name = _friendNameController.text.trim();
    final upi = _friendUpiController.text.trim();
    final amtText = _amountController.text.trim();
    final amt = double.tryParse(amtText) ?? 0.0;

    if (upi.isNotEmpty && name.isNotEmpty && amt > 0) {
      setState(() {
        _generatedLink = _upiService.buildUpiUrl(
          upiId: upi,
          name: name,
          amount: amt,
          note: _selectedExpense != null
              ? 'Split_${_selectedExpense!.merchant.replaceAll(' ', '_')}'
              : 'Split_Bill',
        );
      });
    } else {
      setState(() {
        _generatedLink = '';
      });
    }
  }

  Future<void> _launchUpi() async {
    if (!_formKey.currentState!.validate()) return;

    final name = _friendNameController.text.trim();
    final upi = _friendUpiController.text.trim();
    final amt = double.parse(_amountController.text.trim());

    final success = await _upiService.launchUpiPayment(
      upiId: upi,
      name: name,
      amount: amt,
      note: _selectedExpense != null
          ? 'Split_${_selectedExpense!.merchant.replaceAll(' ', '_')}'
          : 'Split_Bill',
    );

    if (!success) {
      // Fallback dialog showing the raw link (very useful on desktop/emulators)
      if (mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF1E222B),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: const Row(
              children: [
                Icon(Icons.link, color: Color(0xFF38BDF8)),
                SizedBox(width: 8),
                Text('UPI Intent Link', style: TextStyle(color: Colors.white)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'No native UPI applications could be opened automatically on this device.',
                  style: TextStyle(color: Colors.grey, fontSize: 13),
                ),
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF13151A),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: SelectableText(
                    _generatedLink,
                    style: const TextStyle(color: Colors.grey, fontSize: 11, fontFamily: 'monospace'),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Dismiss', style: TextStyle(color: Color(0xFF38BDF8))),
              ),
            ],
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator(color: Color(0xFF3B82F6)));
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(24.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'UPI Bill Splitter',
            style: TextStyle(
              color: Colors.white,
              fontSize: 32,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Settle repayments directly using free native peer-to-peer UPI deep links.',
            style: TextStyle(color: Colors.grey[400], fontSize: 16),
          ),
          const SizedBox(height: 32),

          Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Dropdown to pick existing expense
                DropdownButtonFormField<Expense>(
                  dropdownColor: const Color(0xFF1E222B),
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: 'Select Expense to Split',
                    labelStyle: TextStyle(color: Colors.grey[400]),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: Colors.grey[800]!),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFF3B82F6)),
                    ),
                  ),
                  items: _expenses
                      .map((exp) => DropdownMenuItem(
                            value: exp,
                            child: Text('${exp.merchant} (${formatRupees(exp.amount)})'),
                          ))
                      .toList(),
                  onChanged: _onExpenseSelected,
                ),
                const SizedBox(height: 20),

                // Friend name
                TextFormField(
                  controller: _friendNameController,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: "Friend's Name",
                    labelStyle: TextStyle(color: Colors.grey[400]),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: Colors.grey[800]!),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFF3B82F6)),
                    ),
                  ),
                  onChanged: (_) => _updateGeneratedLink(),
                  validator: (value) =>
                      value == null || value.isEmpty ? 'Please enter a name' : null,
                ),
                const SizedBox(height: 20),

                // Friend's UPI VPA
                TextFormField(
                  controller: _friendUpiController,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: "Friend's UPI Address (VPA)",
                    labelStyle: TextStyle(color: Colors.grey[400]),
                    hintText: 'e.g. name@upi',
                    hintStyle: TextStyle(color: Colors.grey[700]),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: Colors.grey[800]!),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFF3B82F6)),
                    ),
                  ),
                  onChanged: (_) => _updateGeneratedLink(),
                  validator: (value) {
                    if (value == null || value.isEmpty) return 'Please enter UPI address';
                    if (!value.contains('@')) return 'Invalid UPI format (must contain @)';
                    return null;
                  },
                ),
                const SizedBox(height: 20),

                // Repayment split amount
                TextFormField(
                  controller: _amountController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    labelText: 'Split Amount (INR)',
                    labelStyle: TextStyle(color: Colors.grey[400]),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: Colors.grey[800]!),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFF3B82F6)),
                    ),
                  ),
                  onChanged: (_) => _updateGeneratedLink(),
                  validator: (value) {
                    if (value == null || value.isEmpty) return 'Please enter split amount';
                    if (double.tryParse(value) == null) return 'Please enter a valid number';
                    return null;
                  },
                ),
                const SizedBox(height: 32),

                // Dynamic UI Receipt Preview card
                if (_generatedLink.isNotEmpty) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E222B),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFF38BDF8).withAlpha(50)),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF38BDF8).withAlpha(10),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Settlement Details',
                              style: TextStyle(
                                color: Color(0xFF38BDF8),
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Icon(Icons.payment_rounded, color: Colors.grey[600], size: 18),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Recipient VPA:', style: TextStyle(color: Colors.grey, fontSize: 13)),
                            Text(_friendUpiController.text, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Recipient Name:', style: TextStyle(color: Colors.grey, fontSize: 13)),
                            Text(_friendNameController.text, style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Settle Amount:', style: TextStyle(color: Colors.grey, fontSize: 13)),
                            Text(formatRupees(double.tryParse(_amountController.text) ?? 0), style: const TextStyle(color: Colors.green, fontSize: 15, fontWeight: FontWeight.bold)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                ],

                // Action Launcher Button
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton.icon(
                    onPressed: _generatedLink.isEmpty ? null : _launchUpi,
                    icon: const Icon(Icons.send_to_mobile_rounded),
                    label: const Text(
                      'Request Split Payment',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF3B82F6),
                      foregroundColor: Colors.white,
                      disabledBackgroundColor: Colors.grey[850],
                      disabledForegroundColor: Colors.grey[600],
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
