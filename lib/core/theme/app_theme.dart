import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Central design system for the app.
///
/// Light and dark themes are built from a shared structure so surfaces,
/// typography, spacing rhythm, and component shapes stay consistent. Prefer
/// [Theme.of(context)] / [ColorScheme] in widgets; the static color fields are
/// kept for backward compatibility with existing code.
class AppTheme {
  AppTheme._();

  // Brand accent.
  static const Color primary = Color(0xFF4F46E5);
  static const Color primaryDark = Color(0xFF818CF8);

  // Money action accent - used on purchase/buy CTA buttons.
  // Light: 0xFFF59E0B (Amber 500) with 0xFF1F2937 text -> ~6.0:1 contrast.
  // Dark:  0xFFFBBF24 (Amber 400 / brandGold) with 0xFF111827 text -> ~7.87:1 contrast.
  static const Color moneyAction = Color(0xFFF59E0B);
  static const Color moneyActionOn = Color(0xFF1F2937);
  static const Color moneyActionDark = Color(0xFFFBBF24);
  static const Color moneyActionOnDark = Color(0xFF111827);

  // Brand gold accent (used on login emblem and test buttons).
  static const Color brandGold = Color(0xFFFBBF24);

  static Color moneyActionOf(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? moneyActionDark
        : moneyAction;
  }

  static Color moneyActionOnOf(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? moneyActionOnDark
        : moneyActionOn;
  }

  // Success tokens.
  static const Color successLight = Color(0xFF15803D); // ~5.0:1 on white
  static const Color successDark = Color(0xFF4ADE80);  // ~10.0:1 on dark surface

  static Color successOf(BuildContext context) {
    return Theme.of(context).brightness == Brightness.dark
        ? successDark
        : successLight;
  }

  /// Foreground on photos/gradients/dark scrims; intentionally fixed for contrast.
  static const Color onMedia = Colors.white;
  static const Color onMediaMuted = Color(0xB3FFFFFF); // white70

  // Backward-compatible light defaults (do not use for theme-dependent UI).
  static const Color background = Color(0xFFF6F7FB);
  static const Color cardColor = Colors.white;
  static const Color textPrimary = Color(0xFF111827);
  static const Color textSecondary = Color(0xFF6B7280);

  // Shared shape tokens.
  static const double radiusSm = 10;
  static const double radiusMd = 14;
  static const double radiusLg = 18;
  static const double radiusXl = 24;

  static const BorderRadius brSm = BorderRadius.all(Radius.circular(radiusSm));
  static const BorderRadius brMd = BorderRadius.all(Radius.circular(radiusMd));
  static const BorderRadius brLg = BorderRadius.all(Radius.circular(radiusLg));
  static const BorderRadius brXl = BorderRadius.all(Radius.circular(radiusXl));

  static ThemeData get light => _build(
    brightness: Brightness.light,
    seed: primary,
    primary: const Color(0xFF4F46E5),
    onPrimary: Colors.white,
    secondary: const Color(0xFF0EA5E9),
    scaffold: const Color(0xFFF6F7FB),
    surface: Colors.white,
    surfaceAlt: const Color(0xFFF0F2F8),
    onSurface: const Color(0xFF111827),
    onSurfaceVariant: const Color(0xFF6B7280),
    outline: const Color(0xFFD6DAE6),
    outlineVariant: const Color(0xFFE6E8F0),
    error: const Color(0xFFDC2626),
  );

  static ThemeData get dark => _build(
    brightness: Brightness.dark,
    seed: primary,
    primary: const Color(0xFF818CF8),
    onPrimary: const Color(0xFF111827),
    secondary: const Color(0xFF38BDF8),
    scaffold: const Color(0xFF0B0F17),
    surface: const Color(0xFF151A24),
    surfaceAlt: const Color(0xFF1D2431),
    onSurface: const Color(0xFFF3F4F6),
    onSurfaceVariant: const Color(0xFFA3ADC2),
    outline: const Color(0xFF364055),
    outlineVariant: const Color(0xFF2A3142),
    error: const Color(0xFFF87171),
  );

  static ThemeData _build({
    required Brightness brightness,
    required Color seed,
    required Color primary,
    required Color onPrimary,
    required Color secondary,
    required Color scaffold,
    required Color surface,
    required Color surfaceAlt,
    required Color onSurface,
    required Color onSurfaceVariant,
    required Color outline,
    required Color outlineVariant,
    required Color error,
  }) {
    final isDark = brightness == Brightness.dark;
    final scheme = ColorScheme.fromSeed(seedColor: seed, brightness: brightness)
        .copyWith(
          primary: primary,
          onPrimary: onPrimary,
          secondary: secondary,
          error: error,
          surface: surface,
          onSurface: onSurface,
          onSurfaceVariant: onSurfaceVariant,
          surfaceContainerLowest: scaffold,
          surfaceContainerLow: isDark
              ? const Color(0xFF111621)
              : const Color(0xFFF9FAFD),
          surfaceContainer: surfaceAlt,
          surfaceContainerHigh: isDark
              ? const Color(0xFF232C3B)
              : const Color(0xFFECEFF6),
          outline: outline,
          outlineVariant: outlineVariant,
        );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffold,
      visualDensity: VisualDensity.standard,
    );

    final textTheme = GoogleFonts.interTextTheme(base.textTheme)
        .copyWith(
          headlineSmall: GoogleFonts.inter(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            color: onSurface,
          ),
          titleLarge: GoogleFonts.inter(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
            color: onSurface,
          ),
          titleMedium: GoogleFonts.inter(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
            color: onSurface,
          ),
          titleSmall: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: onSurface,
          ),
          bodyLarge: GoogleFonts.inter(
            fontSize: 16,
            height: 1.45,
            color: onSurface,
          ),
          bodyMedium: GoogleFonts.inter(
            fontSize: 14,
            height: 1.45,
            color: onSurface,
          ),
          bodySmall: GoogleFonts.inter(
            fontSize: 12,
            height: 1.4,
            color: onSurfaceVariant,
          ),
          labelLarge: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: onSurface,
          ),
          labelMedium: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: onSurfaceVariant,
          ),
        )
        .apply(bodyColor: onSurface, displayColor: onSurface);

    final inputFill = isDark ? surfaceAlt : surface;
    final border = OutlineInputBorder(
      borderRadius: brMd,
      borderSide: BorderSide(color: outlineVariant),
    );

    return base.copyWith(
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: scaffold,
        foregroundColor: onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
        iconTheme: IconThemeData(color: onSurface),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: brLg,
          side: BorderSide(
            color: outlineVariant.withValues(alpha: isDark ? 0.7 : 0.55),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputFill,
        hintStyle: textTheme.bodyMedium?.copyWith(color: onSurfaceVariant),
        labelStyle: textTheme.bodyMedium?.copyWith(color: onSurfaceVariant),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: border,
        enabledBorder: border,
        focusedBorder: OutlineInputBorder(
          borderRadius: brMd,
          borderSide: BorderSide(color: primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: brMd,
          borderSide: BorderSide(color: error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: brMd,
          borderSide: BorderSide(color: error, width: 1.6),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          disabledBackgroundColor: primary.withValues(alpha: 0.45),
          disabledForegroundColor: onPrimary.withValues(alpha: 0.8),
          minimumSize: const Size.fromHeight(52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: const RoundedRectangleBorder(borderRadius: brMd),
          textStyle: textTheme.labelLarge,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: onPrimary,
          elevation: 0,
          minimumSize: const Size.fromHeight(48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: const RoundedRectangleBorder(borderRadius: brMd),
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          minimumSize: const Size.fromHeight(48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          side: BorderSide(color: outline),
          shape: const RoundedRectangleBorder(borderRadius: brMd),
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          textStyle: textTheme.labelLarge,
          shape: const RoundedRectangleBorder(borderRadius: brSm),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: isDark ? surfaceAlt : surface,
        selectedColor: primary.withValues(alpha: isDark ? 0.22 : 0.14),
        side: BorderSide(color: outlineVariant),
        shape: const StadiumBorder(),
        labelStyle: textTheme.labelMedium?.copyWith(color: onSurface),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      dividerTheme: DividerThemeData(
        color: outlineVariant.withValues(alpha: isDark ? 0.9 : 0.8),
        thickness: 1,
        space: 1,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: primary.withValues(alpha: isDark ? 0.22 : 0.14),
        elevation: 0,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => textTheme.labelMedium?.copyWith(
            color: states.contains(WidgetState.selected)
                ? primary
                : onSurfaceVariant,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? primary
                : onSurfaceVariant,
          ),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? surfaceAlt : const Color(0xFF1F2937),
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: isDark ? onSurface : Colors.white,
        ),
        shape: const RoundedRectangleBorder(borderRadius: brMd),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(borderRadius: brXl),
        titleTextStyle: textTheme.titleMedium,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: onSurfaceVariant,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: onSurfaceVariant,
        textColor: onSurface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        shape: const RoundedRectangleBorder(borderRadius: brMd),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? onPrimary : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? primary
              : outlineVariant.withValues(alpha: 0.9),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primary,
        linearTrackColor: outlineVariant.withValues(alpha: 0.5),
      ),
      searchBarTheme: SearchBarThemeData(
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: WidgetStatePropertyAll(inputFill),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: brMd,
            side: BorderSide(color: outlineVariant),
          ),
        ),
        hintStyle: WidgetStatePropertyAll(
          textTheme.bodyMedium?.copyWith(color: onSurfaceVariant),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primary,
        foregroundColor: onPrimary,
        elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: brMd),
      ),
    );
  }
}

/// Spacing constants used across redesigned screens.
class AppSpacing {
  AppSpacing._();
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
}
