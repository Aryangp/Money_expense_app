class Expense {
  final String id;
  final double amount;
  final String type; // 'debit' | 'credit'
  final String merchant;
  final DateTime date;
  final String category;
  final String? originalSmsId;

  Expense({
    required this.id,
    required this.amount,
    required this.type,
    required this.merchant,
    required this.date,
    required this.category,
    this.originalSmsId,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'amount': amount,
        'type': type,
        'merchant': merchant,
        'date': date.toIso8601String(),
        'category': category,
        'originalSmsId': originalSmsId,
      };

  factory Expense.fromJson(Map<String, dynamic> json) => Expense(
        id: json['id'] as String,
        amount: (json['amount'] as num).toDouble(),
        type: json['type'] as String,
        merchant: json['merchant'] as String,
        date: DateTime.parse(json['date'] as String),
        category: json['category'] as String,
        originalSmsId: json['originalSmsId'] as String?,
      );
}
