import 'package:flutter/material.dart';

/// Primary action button used across the app.
///
/// Uses the global [FilledButtonTheme] so it adapts to light/dark mode. A custom
/// [backgroundColor]/[foregroundColor] can be provided for branded surfaces
/// (e.g. the login card) without breaking the default theme.
class AppButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final Widget child;
  final bool loading;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final double? height;

  const AppButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.loading = false,
    this.backgroundColor,
    this.foregroundColor,
    this.height,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = backgroundColor ?? scheme.primary;
    final fg = foregroundColor ?? scheme.onPrimary;
    return SizedBox(
      width: double.infinity,
      height: height ?? 52,
      child: FilledButton(
        onPressed: loading ? null : onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: bg,
          foregroundColor: fg,
          disabledBackgroundColor: bg.withValues(alpha: 0.45),
        ),
        child: loading
            ? SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.4,
                  color: fg,
                ),
              )
            : DefaultTextStyle.merge(
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
                child: IconTheme.merge(
                  data: IconThemeData(color: fg),
                  child: child,
                ),
              ),
      ),
    );
  }
}
