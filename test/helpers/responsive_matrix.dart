import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// Standard device logical sizes used by the Phase 6 responsive matrix.
const kResponsiveSizes = <Size>[
  Size(320, 568),
  Size(360, 640),
  Size(360, 800),
  Size(393, 852),
  Size(412, 915),
  Size(430, 932),
  Size(600, 960),
  Size(800, 1280),
];

const kResponsiveTextScales = <double>[1.0, 1.3, 1.5, 2.0];

/// Pumps [child] under a [MaterialApp] with controlled size, text scale,
/// brightness, orientation and view insets/padding. Resets view state in
/// [addTearDown].
Future<void> pumpResponsive(
  WidgetTester tester, {
  required Widget child,
  required Size logicalSize,
  double textScale = 1.0,
  Brightness brightness = Brightness.light,
  Orientation orientation = Orientation.portrait,
  EdgeInsets padding = EdgeInsets.zero,
  EdgeInsets viewInsets = EdgeInsets.zero,
  List overrides = const [],
  ThemeData? theme,
  ThemeData? darkTheme,
}) async {
  final view = tester.view;
  final effectiveSize = orientation == Orientation.landscape
      ? Size(logicalSize.height, logicalSize.width)
      : logicalSize;

  view.devicePixelRatio = 1.0;
  view.physicalSize = effectiveSize;

  addTearDown(view.resetPhysicalSize);
  addTearDown(view.resetDevicePixelRatio);
  addTearDown(view.resetPadding);
  addTearDown(view.resetViewInsets);
  addTearDown(view.resetViewPadding);

  await tester.pumpWidget(
    ProviderScope(
      overrides: overrides.cast(),
      child: MediaQuery(
        data: MediaQueryData(
          size: effectiveSize,
          devicePixelRatio: 1.0,
          textScaler: TextScaler.linear(textScale),
          padding: padding,
          viewPadding: padding,
          viewInsets: viewInsets,
          platformBrightness: brightness,
        ),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme:
              theme ??
              ThemeData(
                useMaterial3: true,
                colorScheme: ColorScheme.fromSeed(
                  seedColor: const Color(0xFF4F46E5),
                  brightness: Brightness.light,
                ),
              ),
          darkTheme:
              darkTheme ??
              ThemeData(
                useMaterial3: true,
                colorScheme: ColorScheme.fromSeed(
                  seedColor: const Color(0xFF4F46E5),
                  brightness: Brightness.dark,
                ),
              ),
          themeMode: brightness == Brightness.dark
              ? ThemeMode.dark
              : ThemeMode.light,
          home: child,
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

/// Fails if the current frame reports a RenderFlex overflow.
void expectNoOverflow(WidgetTester tester) {
  final exception = tester.takeException();
  if (exception == null) return;
  final message = exception.toString();
  if (message.contains('overflowed') || message.contains('OVERFLOW')) {
    fail('Layout overflow detected: $message');
  }
  // Re-throw unrelated exceptions so real failures are not hidden.
  throw exception;
}
