import 'package:flutter_test/flutter_test.dart';
import 'package:myapp/features/collection/utils/run_guide_parser.dart';

void main() {
  group('parseRunGuide', () {
    test('empty / whitespace input returns empty list', () {
      expect(parseRunGuide(''), <GuideStep>[]);
      expect(parseRunGuide('   '), <GuideStep>[]);
      expect(parseRunGuide('\n\n'), <GuideStep>[]);
    });

    test('garbage input degrades to a single paragraph step', () {
      final steps = parseRunGuide('random text\nno step headers here');
      expect(steps.length, greaterThan(0));
      final hasParagraph = steps.any((s) => s.blocks.any((b) => b is GuideBlockParagraph));
      expect(hasParagraph, isTrue);
    });

    test('unclosed fence closes at end of step', () {
      const raw = '''Step 1 - First
Some text
\`\`\`
incomplete code
''';
      final steps = parseRunGuide(raw);
      expect(steps.length, 1);
      final codeBlock = steps[0].blocks.whereType<GuideBlockCode>().toList();
      expect(codeBlock.length, 1);
      expect(codeBlock.first.content.trim(), 'incomplete code');
    });

    test('different dash styles for step header are accepted', () {
      const raw = '''Intro text ignored
Step 1 – Extract ZIP Folder

Step 2 — Open VS Code

Step 3 - Run command
''';
      final steps = parseRunGuide(raw);
      // Intro text creates an implicit step; the three real steps follow.
      expect(steps.length, greaterThanOrEqualTo(3));
      final titles = steps.where((s) => s.title.isNotEmpty).map((s) => s.title).toList();
      expect(titles, ['Extract ZIP Folder', 'Open VS Code', 'Run command']);
    });

    // ─── Windows fixture (5 steps) ────────────────────────────────────────
    test('Windows fixture parses into exactly 5 steps with correct content',
        () {
      const raw = '''Step 1 – Extract ZIP Folder
1. Right-click `index.zip`.
2. Select Extract All.
3. Open the extracted `index` folder.
4. Click Extract.

Step 2 – Open Project in VS Code
1. Open VS Code.
2. Click File → Open Folder.
3. Select the extracted `index` folder.
4. Click Select Folder.

Step 3 – Open Terminal
Press:
Ctrl + `

Step 4 – Run Project
Type this command

python -m http.server 8000

Expected Output
Serving HTTP on :: port 8000

Step 5 – Open Browser
1. Open any browser.
2. Go to http://localhost:8000.
''';
      final steps = parseRunGuide(raw);
      final realSteps = steps.where((s) => s.title.isNotEmpty).toList();
      expect(realSteps.length, 5, reason: 'Windows fixture should have 5 steps');

      // Step 2 (index 1): 4 ordered list items
      final step2 = realSteps[1];
      expect(step2.title, 'Open Project in VS Code');
      final orderedItems = step2.blocks.whereType<GuideBlockListItem>().toList();
      expect(orderedItems.length, 4);

      // Step 4 (index 3): contains code-like content and expected output text
      final step4 = realSteps[3];
      expect(step4.title, 'Run Project');
      final allText = step4.blocks
          .whereType<GuideBlockParagraph>()
          .map((p) => p.text)
          .join('\n');
      expect(allText.contains('python -m http.server 8000'), isTrue);
      expect(allText.contains('Serving HTTP on :: port 8000'), isTrue);

      // Step 5: correct title
      expect(realSteps[4].title, 'Open Browser');
    });

    // ─── Linux fixture (6 steps, with actual fenced code blocks) ──────────
    test('Linux fixture parses into 6 steps with fenced commands', () {
      const raw = r'''Ubuntu / Linux terminal commands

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
      final steps = parseRunGuide(raw);
      final realSteps = steps.where((s) => s.title.isNotEmpty).toList();
      expect(realSteps.length, 6, reason: 'Linux fixture should have 6 steps');

      // Step 1: code block
      expect(realSteps[0].title, 'Extract ZIP Folder');
      final codes1 = realSteps[0].blocks.whereType<GuideBlockCode>().toList();
      expect(codes1.length, 1);
      expect(codes1[0].content.trim(), 'unzip index.zip');

      // Step 5 (index 4): code + expected output
      final step5 = realSteps[4];
      expect(step5.title, 'Run Project');
      final codes5 = step5.blocks.whereType<GuideBlockCode>().toList();
      final outputs5 =
          step5.blocks.whereType<GuideBlockExpectedOutput>().toList();
      expect(codes5.length, 1);
      expect(codes5[0].content.trim(), 'python3 -m http.server 8000');
      expect(outputs5.length, 1);
      expect(outputs5[0].content.trim(), 'Serving HTTP on 0.0.0.0 port 8000');

      // Step 6: code block
      final step6 = realSteps[5];
      expect(step6.title, 'Open Browser');
      final codes6 = step6.blocks.whereType<GuideBlockCode>().toList();
      expect(codes6.length, 1);
      expect(codes6[0].content.trim(), 'http://localhost:8000');
    });

    test('bullet points render as unordered blocks', () {
      const raw = '''Step 1 - Basics
- First item
* Second item
- Third item
''';
      final steps = parseRunGuide(raw);
      final realSteps = steps.where((s) => s.title.isNotEmpty).toList();
      expect(realSteps.length, 1);
      final bullets = realSteps[0].blocks.whereType<GuideBlockListItem>().toList();
      expect(bullets.length, 3);
      expect(bullets.every((b) => !b.ordered), isTrue);
    });
  });
}
