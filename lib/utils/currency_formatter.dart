/// Formats a double value into Indian Rupee string representation.
/// Uses Indian numbering system:
///   ₹999.00          → amounts below 1,000
///   ₹1,500.00        → thousands
///   ₹12,500.00       → ten-thousands
///   ₹1,25,000.00     → lakhs
///   ₹10,00,000.00    → ten lakhs
///   ₹1,00,00,000.00  → crores
/// [showDecimals] controls whether .xx decimals are shown (default true).
String formatRupees(double amount, {bool showDecimals = true}) {
  final isNegative = amount < 0;
  final abs = amount.abs();

  // Split into integer and decimal
  final intPart = abs.truncate();
  final decPart = (abs - intPart).toStringAsFixed(2).substring(1); // ".xx"

  final formatted = _formatIndian(intPart);
  final result = showDecimals ? '₹$formatted$decPart' : '₹$formatted';

  return isNegative ? '-$result' : result;
}

/// Applies Indian comma grouping: last 3 digits, then groups of 2 from right
String _formatIndian(int n) {
  final s = n.toString();
  if (s.length <= 3) return s;

  // Last 3 digits are always grouped together
  final last3 = s.substring(s.length - 3);
  final remaining = s.substring(0, s.length - 3);

  // Group remaining digits in chunks of 2 from the right
  final buf = StringBuffer();
  for (var i = 0; i < remaining.length; i++) {
    if (i > 0 && (remaining.length - i) % 2 == 0) {
      buf.write(',');
    }
    buf.write(remaining[i]);
  }
  return '${buf.toString()},$last3';
}
