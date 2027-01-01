import 'package:flutter/material.dart';
import '../utils/currency_formatter.dart';

class DonutChart extends StatelessWidget {
  final Map<String, double> categorySpends;
  final Map<String, Color> categoryColors;
  final double totalSpend;

  const DonutChart({
    super.key,
    required this.categorySpends,
    required this.categoryColors,
    required this.totalSpend,
  });

  @override
  Widget build(BuildContext context) {
    if (totalSpend == 0) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24.0),
          child: Column(
            children: [
              Icon(Icons.pie_chart_outline_rounded, color: Colors.grey[700], size: 40),
              const SizedBox(height: 8),
              Text(
                'No spends logged to display breakdown.',
                style: TextStyle(color: Colors.grey[500], fontSize: 13),
              ),
            ],
          ),
        ),
      );
    }

    // Filter out zero-spends for clean painter array
    final activeCategories = categorySpends.entries
        .where((e) => e.value > 0)
        .toList();

    final values = activeCategories.map((e) => e.value).toList();
    final colors = activeCategories.map((e) => categoryColors[e.key] ?? Colors.purpleAccent).toList();

    return Row(
      children: [
        // Donut Chart Graphic Container
        Stack(
          alignment: Alignment.center,
          children: [
            SizedBox(
              width: 110,
              height: 110,
              child: CustomPaint(
                painter: DonutChartPainter(values: values, colors: colors),
              ),
            ),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Outflow',
                  style: TextStyle(color: Colors.grey[500], fontSize: 11, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 2),
                Text(
                  formatRupees(totalSpend, showDecimals: false),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(width: 24),
        
        // Legends
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: activeCategories.map((entry) {
              final cat = entry.key;
              final amount = entry.value;
              final pct = (amount / totalSpend) * 100;
              final color = categoryColors[cat] ?? Colors.purpleAccent;

              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 4.0),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        cat,
                        style: const TextStyle(color: Colors.white70, fontSize: 12),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      '${pct.toStringAsFixed(0)}% (${formatRupees(amount, showDecimals: false)})',
                      style: TextStyle(color: Colors.grey[400], fontSize: 11),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}

class DonutChartPainter extends CustomPainter {
  final List<double> values;
  final List<Color> colors;

  DonutChartPainter({required this.values, required this.colors});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;
    const strokeWidth = 12.0;
    final rect = Rect.fromCircle(center: center, radius: radius - strokeWidth / 2);

    final total = values.fold(0.0, (sum, val) => sum + val);
    if (total == 0) return;

    var startAngle = -3.1415926535 / 2; // Start from top
    for (var i = 0; i < values.length; i++) {
      final sweepAngle = (values[i] / total) * 3.1415926535 * 2;

      final paint = Paint()
        ..color = colors[i]
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;

      // Draw arc slightly shorter if there are multiple segments to show segment gaps
      canvas.drawArc(rect, startAngle, sweepAngle, false, paint);
      startAngle += sweepAngle;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
