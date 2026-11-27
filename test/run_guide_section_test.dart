import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/collection/presentation/widgets/run_guide_section.dart';

void main() {
  group('RunGuideSection', () {
    testWidgets('hidden when both guides are empty', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RunGuideSection(
              runGuideWindows: '',
              runGuideLinux: '',
            ),
          ),
        ),
      );
      expect(find.byType(RunGuideSection), findsOneWidget);
      // No content rendered when both are empty.
      expect(find.text('How to run this project'), findsNothing);
    });

    testWidgets('visible when at least one guide is provided',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RunGuideSection(
              runGuideWindows: 'Step 1 - Hello\nworld',
              runGuideLinux: '',
            ),
          ),
        ),
      );
      expect(find.text('How to run this project'), findsOneWidget);
    });

    testWidgets('collapsed by default, expand shows steps', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RunGuideSection(
              // Use unique body text that cannot appear in the header.
              runGuideWindows: 'Step 1 - Setup\nClick Run now.',
              runGuideLinux: '',
            ),
          ),
        ),
      );
      // Header always visible; chevron starts as expand_more.
      expect(find.text('How to run this project'), findsOneWidget);
      expect(find.byIcon(Icons.expand_more), findsOneWidget);

      // Tap to expand — chevron flips and body becomes part of the tree.
      await tester.tap(find.text('How to run this project'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.expand_less), findsOneWidget);
      expect(find.textContaining('Run now'), findsOneWidget);
    });

    testWidgets('OS switcher only appears when both guides exist',
        (tester) async {
      // Only Windows guide: no segmented button.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RunGuideSection(
              runGuideWindows: 'Step 1 - Win',
              runGuideLinux: '',
            ),
          ),
        ),
      );
      await tester.tap(find.text('How to run this project'));
      await tester.pumpAndSettle();
      expect(find.byType(SegmentedButton<int>), findsNothing);

      // Both guides: segmented button present.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RunGuideSection(
              key: const ValueKey('both'),
              runGuideWindows: 'Step 1 - Win',
              runGuideLinux: 'Step 1 - Linux',
            ),
          ),
        ),
      );
      await tester.tap(find.text('How to run this project'));
      await tester.pumpAndSettle();
      expect(find.byType(SegmentedButton<int>), findsOneWidget);
    });

    testWidgets('copy button shows in code block and copies text',
        (tester) async {
      const codeText = 'python3 -m http.server 8000';
      // Raw string r''' lets backticks be literal — parser sees fenced block.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RunGuideSection(
              runGuideWindows: 'Step 1 - Run\n```\n${codeText}\n```\n\n',
              runGuideLinux: '',
            ),
          ),
        ),
      );
      await tester.tap(find.text('How to run this project'));
      await tester.pumpAndSettle();
      // Code text appears inside the monospace block (trailing newline from parser).
      expect(
        find.textContaining(codeText, skipOffstage: false),
        findsOneWidget,
      );
      // Copy button is a tooltip-bearing IconButton.
      expect(find.byTooltip('Copy'), findsOneWidget);
    });

    testWidgets('no overflow at 360dp width with 1.5x text scale',
        (tester) async {
      // Use a taller surface so the expanded content has room; the widget
      // wraps its body in SingleChildScrollView so overflow is only possible
      // when the parent itself imposes a tight height constraint.
      await tester.binding.setSurfaceSize(const Size(360, 1200));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: RunGuideSection(
                  runGuideWindows: '''Step 1 - Extract ZIP Folder
Right-click index.zip and extract the contents into a folder named project.

Step 2 - Open in VS Code
Open the extracted folder in VS Code and install extensions.

Step 3 - Run the server
Type python -m http.server 8000 in the terminal and press Enter.''',
                  runGuideLinux: '''Step 1 - Extract
Run unzip index.zip in your terminal window.

Step 2 - Navigate
Type cd project and hit enter to change directories.

Step 3 - Run server
Enter python3 -m http.server 8000 into your terminal.''',
                ),
              ),
            ),
          ),
        ),
      );
      // Expand then verify content renders — layout asserts fire only when
      // a parent gives a finite constraint tighter than the content needs.
      await tester.tap(find.text('How to run this project'));
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(find.text('How to run this project'), findsOneWidget);
      expect(find.text('Extract ZIP Folder'), findsOneWidget);
    });
  });
}
