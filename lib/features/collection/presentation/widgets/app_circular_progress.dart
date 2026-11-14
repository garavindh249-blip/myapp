import 'package:flutter/material.dart';


class AppCircularProgressIndicator extends StatelessWidget {
  final double strokeWidth;

  AppCircularProgressIndicator({super.key, this.strokeWidth = 3.0});

  @override
  Widget build(BuildContext context) {
    return CircularProgressIndicator(
      strokeWidth: strokeWidth,
      color: Theme.of(context).colorScheme.primary,
    );
  }
}
