// 360x640 / 320x568 × textScale 1.0/1.5/2.0 × light+dark checks for the
// expanded run guide, in both app themes. The guide lives inside the detail
// page's own scroll view, so these tests pump it inside a ListView to mirror
// that natural page scrolling.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:myapp/core/theme/app_theme.dart';
import 'package:myapp/features/collection/presentation/widgets/run_guide_section.dart';

import 'helpers/responsive_matrix.dart';

const _windowsGuide = '''Step 1 – Extract ZIP Folder
1. Right-click index.zip and choose Extract All.
2. Wait for Windows to finish unpacking every file into the folder.

Step 2 – Open the project in VS Code
1. Open Visual Studio Code.
2. Choose File, then Open Folder, and pick the extracted project folder.
3. Trust the authors when the workspace trust prompt appears.

Step 3 – Open the integrated terminal
Press Ctrl + ` and confirm the prompt points at the project folder.

Step 4 – Run the development server
```
python -m http.server 8000
```

Expected Output
```
Serving HTTP on :: port 8000
```

Step 5 – Open the browser
Visit http://localhost:8000 and confirm the home page renders.
''';

const _linuxGuide = '''Ubuntu / Linux terminal commands

Step 1 - Extract ZIP Folder
```
unzip index.zip
```

Step 2 - Open Project Folder
```
cd index
```

Step 3 - Open VS Code
```
code .
```

Step 4 - Check Python
```
python3 --version
```

Step 5 - Run Project
```
python3 -m http.server 8000
```

Expected Output
```
Serving HTTP on 0.0.0.0 port 8000
```

Step 6 - Open Browser
```
http://localhost:8000
```
''';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  // Cover every size × scale × theme combo from the matrix helpers.
  final combos = [
    for (final size in kResponsiveSizes)
      for (final scale in const [1.0, 1.5, 2.0])
        for (final brightness in [Brightness.light, Brightness.dark])
          (size: size, textScale: scale, brightness: brightness),
  ];

  for (final c in combos) {
    final w = c.size.width.toStringAsFixed(0);
    final h = c.size.height.toStringAsFixed(0);
    final label = '${c.textScale}x, ${c.brightness == Brightness.light ? "light" : "dark"}';
    testWidgets(
      'expanded long guide at ${w}x${h}, $label: no overflow and '
      '48dp copy targets',
      (tester) async {
        await pumpResponsive(
          tester,
          child: Scaffold(
            body: ListView(
              padding: const EdgeInsets.all(16),
              children: const [
                RunGuideSection(
                  runGuideWindows: _windowsGuide,
                  runGuideLinux: _linuxGuide,
                ),
              ],
            ),
          ),
          logicalSize: c.size,
          textScale: c.textScale,
          brightness: c.brightness,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
        );

        await tester.ensureVisible(find.text('How to run this project'));
        await tester.tap(find.text('How to run this project'));
        await tester.pumpAndSettle(const Duration(seconds: 1));
        expectNoOverflow(tester);
        _expectCopyTargetsAtLeast48(tester);

        // Switch to Linux and check again.
        await tester.ensureVisible(find.text('Linux'));
        await tester.tap(find.text('Linux'));
        await tester.pumpAndSettle(const Duration(seconds: 1));
        expectNoOverflow(tester);
        _expectCopyTargetsAtLeast48(tester);

        // Horizontal-only scroll views inside RunGuideSection.
        final scrollViews = tester
            .widgetList<SingleChildScrollView>(
              find.descendant(
                of: find.byType(RunGuideSection),
                matching: find.byType(SingleChildScrollView),
              ),
            )
            .toList();
        expect(scrollViews, isNotEmpty);
        for (final view in scrollViews) {
          expect(
            view.scrollDirection,
            Axis.horizontal,
            reason: 'RunGuideSection must not nest vertical scrolling',
          );
        }
      },
    );
  }
}

void _expectCopyTargetsAtLeast48(WidgetTester tester) {
  final copies = find.byTooltip('Copy');
  expect(copies, findsWidgets);
  for (var i = 0; i < copies.evaluate().length; i++) {
    final size = tester.getSize(copies.at(i));
    expect(
      size.width,
      greaterThanOrEqualTo(48),
      reason: 'copy button $i width must stay a 48dp tap target',
    );
    expect(
      size.height,
      greaterThanOrEqualTo(48),
      reason: 'copy button $i height must stay a 48dp tap target',
    );
  }
}
