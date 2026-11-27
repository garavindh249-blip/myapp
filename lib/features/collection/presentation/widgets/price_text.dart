import 'package:flutter/material.dart';

class RupeePriceText extends StatelessWidget {
  final int price;
  final TextStyle? style;

  const RupeePriceText({super.key, required this.price, this.style});

  String _indianFormat(int n) {
    final s = n.abs().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buffer.write(',');
      buffer.write(s[i]);
    }
    return '${n < 0 ? '-' : ''}${buffer.toString()}';
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (price == 0) {
      return Text(
        'Free',
        style: style?.copyWith(
          color: isDark ? Colors.greenAccent.shade200 : Colors.green.shade700,
          fontWeight: FontWeight.bold,
        ) ?? TextStyle(
          color: isDark ? Colors.greenAccent.shade200 : Colors.green.shade700,
          fontWeight: FontWeight.bold,
        ),
      );
    }
    return Text('₹${_indianFormat(price)}', style: style);
  }
}
