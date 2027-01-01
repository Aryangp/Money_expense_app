class SMSMessageModel {
  final String id;
  final String sender;
  final String body;
  final DateTime date;
  final bool isParsed;
  final double? parsedAmount;
  final String? parsedType; // 'debit' | 'credit'
  final String? parsedMerchant;

  SMSMessageModel({
    required this.id,
    required this.sender,
    required this.body,
    required this.date,
    this.isParsed = false,
    this.parsedAmount,
    this.parsedType,
    this.parsedMerchant,
  });

  SMSMessageModel copyWith({
    bool? isParsed,
    double? parsedAmount,
    String? parsedType,
    String? parsedMerchant,
  }) {
    return SMSMessageModel(
      id: id,
      sender: sender,
      body: body,
      date: date,
      isParsed: isParsed ?? this.isParsed,
      parsedAmount: parsedAmount ?? this.parsedAmount,
      parsedType: parsedType ?? this.parsedType,
      parsedMerchant: parsedMerchant ?? this.parsedMerchant,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'sender': sender,
        'body': body,
        'date': date.toIso8601String(),
        'isParsed': isParsed,
        'parsedAmount': parsedAmount,
        'parsedType': parsedType,
        'parsedMerchant': parsedMerchant,
      };

  factory SMSMessageModel.fromJson(Map<String, dynamic> json) => SMSMessageModel(
        id: json['id'] as String,
        sender: json['sender'] as String,
        body: json['body'] as String,
        date: DateTime.parse(json['date'] as String),
        isParsed: json['isParsed'] as bool? ?? false,
        parsedAmount: (json['parsedAmount'] as num?)?.toDouble(),
        parsedType: json['parsedType'] as String?,
        parsedMerchant: json['parsedMerchant'] as String?,
      );
}
