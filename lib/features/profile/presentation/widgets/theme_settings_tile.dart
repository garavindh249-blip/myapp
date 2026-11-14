import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/theme_mode_provider.dart';
import 'profile_header_card.dart';

/// Lets the user choose light, dark, or system appearance.
///
/// Shown in Profile so the preference is easy to find and applies across the
/// whole app immediately.
class ThemeSettingsTile extends ConsumerWidget {
  ThemeSettingsTile({super.key});

  Future<void> _pickMode(BuildContext context, WidgetRef ref) async {
    final current = ref.read(themeModeProvider);
    final selected = await showModalBottomSheet<ThemeMode>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        final scheme = Theme.of(context).colorScheme;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  'Appearance',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              for (final mode in ThemeMode.values)
                ListTile(
                  leading: Icon(
                    _iconFor(mode),
                    color: mode == current ? scheme.primary : null,
                  ),
                  title: Text(themeModeLabel(mode)),
                  trailing: mode == current
                      ? Icon(Icons.check, color: scheme.primary)
                      : null,
                  onTap: () => Navigator.of(context).pop(mode),
                ),
              SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (selected != null) {
      await ref.read(themeModeProvider.notifier).setMode(selected);
    }
  }

  IconData _iconFor(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return Icons.light_mode_outlined;
      case ThemeMode.dark:
        return Icons.dark_mode_outlined;
      case ThemeMode.system:
        return Icons.brightness_auto_outlined;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    return ProfileTile(
      icon: Icons.palette_outlined,
      title: 'Appearance',
      subtitle: themeModeLabel(mode),
      onTap: () => _pickMode(context, ref),
    );
  }
}
