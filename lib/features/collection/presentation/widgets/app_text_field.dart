import 'package:flutter/material.dart';

import '../../../../shared/widgets/app_text_field.dart' as shared;

/// Collection-flavored wrapper that preserves the original API while delegating
/// to the shared, theme-aware [shared.AppTextField].
class AppTextField extends StatelessWidget {
  final TextEditingController? controller;
  final String label;
  final String hint;
  final String? Function(String?)? validator;
  final TextInputAction? textInputAction;
  final TextCapitalization textCapitalization;
  final int? maxLines;
  final Widget? suffixIcon;
  final bool enabled;
  final ValueChanged<String>? onChanged;
  final TextInputType? keyboardType;

  const AppTextField({
    super.key,
    this.controller,
    required this.label,
    required this.hint,
    this.validator,
    this.textInputAction,
    this.textCapitalization = TextCapitalization.none,
    this.maxLines = 1,
    this.suffixIcon,
    this.enabled = true,
    this.onChanged,
    this.keyboardType,
  });

  @override
  Widget build(BuildContext context) {
    return shared.AppTextField(
      controller: controller,
      label: label,
      hint: hint,
      validator: validator,
      textInputAction: textInputAction,
      textCapitalization: textCapitalization,
      maxLines: maxLines,
      suffixIcon: suffixIcon,
      enabled: enabled,
      onChanged: onChanged,
      keyboardType: keyboardType,
    );
  }
}
