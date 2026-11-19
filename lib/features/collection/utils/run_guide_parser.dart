/// Parsed representation of an owner-written run-guide string.
///
/// The guide format is intentionally simple so owners can write it without
/// knowing Markdown: each step starts with a line like `Step 1 – Title`,
/// then the remaining lines until the next step header become blocks of:
/// paragraphs, numbered lists, bullet lists, fenced code blocks (` ``` … ``` `),
/// and optional Expected Output blocks.
library;

/// One parsed step of a run-guide.
class GuideStep {
  /// Human-readable number (1-based from the step header).
  final int number;

  /// Title extracted from the `Step N – …` header line.
  final String title;

  /// Ordered list of blocks that make up this step's body.
  final List<GuideBlock> blocks;

  const GuideStep({required this.number, required this.title, required this.blocks});
}

/// A single block inside a [GuideStep].
abstract class GuideBlock {}

/// A paragraph of plain text (one or more lines joined with `\n`).
class GuideBlockParagraph extends GuideBlock {
  final String text;
  GuideBlockParagraph(this.text);
}

/// An ordered list item ("1. …", "2. …", etc.) or a bullet ("- …" / "* …").
class GuideBlockListItem extends GuideBlock {
  final bool ordered;
  final int? index;
  final String text;
  GuideBlockListItem({required this.ordered, this.index, required this.text});
}

/// A fenced code block (lines between ```` ``` ```` markers).
class GuideBlockCode extends GuideBlock {
  /// Raw content including any trailing newline.
  final String content;
  GuideBlockCode(this.content);
}

/// An Expected Output block (label + following fenced code block).
class GuideBlockExpectedOutput extends GuideBlock {
  final String content;
  GuideBlockExpectedOutput(this.content);
}

/// Parses [raw] into a list of [GuideStep]s.
///
/// Returns an empty list when [raw] is null, empty, or contains no step
/// headers. Malformed input degrades gracefully: unrecognized lines become
/// paragraph blocks instead of throwing.
List<GuideStep> parseRunGuide(String raw) {
  if (raw.trim().isEmpty) return const [];
  final lines = raw.split('\n');
  final steps = <GuideStep>[];
  // Matches "Step 1 – Title", "STEP 2 — Title", "step 3-Title", etc.
  final stepHeaderRe = RegExp(
    r'^\s*step\s+\d+\s*[-–—\-]\s*(.+)$',
    caseSensitive: false,
  );

  GuideStep? current;
  final StringBuffer paragraphBuf = StringBuffer();
  bool inFence = false;
  final StringBuffer fenceBuf = StringBuffer();
  bool expectingExpectedOutput = false;
  // Tracks whether we've seen the first step header. Before that, accumulated
  // text is saved and attached as an implicit intro step on first-header hit.
  bool sawFirstHeader = false;

  void flushParagraph() {
    final text = paragraphBuf.toString().trimRight();
    if (text.isNotEmpty && current != null) {
      current.blocks.add(GuideBlockParagraph(text));
    }
    paragraphBuf.clear();
  }

  void closeFence() {
    if (!inFence) return;
    inFence = false;
    final content = fenceBuf.toString();
    fenceBuf.clear();
    if (current == null) return;
    if (expectingExpectedOutput) {
      current.blocks.add(GuideBlockExpectedOutput(content));
      expectingExpectedOutput = false;
    } else {
      current.blocks.add(GuideBlockCode(content));
    }
  }

  for (final line in lines) {
    final trimmed = line.trim();

    // Fenced code block toggle: line whose trimmed form starts with three backticks
    if (trimmed.startsWith('```')) {
      if (!inFence) {
        inFence = true;
        fenceBuf.clear();
        continue;
      } else {
        closeFence();
        continue;
      }
    }
    if (inFence) {
      fenceBuf.writeln(line);
      continue;
    }

    // Expected-output label
    if (RegExp(r'^expected\s+output\s*:?\s*$', caseSensitive: false)
        .hasMatch(trimmed)) {
      flushParagraph();
      expectingExpectedOutput = true;
      continue;
    }

    // Step header
    final headerMatch = stepHeaderRe.firstMatch(line);
    if (headerMatch != null) {
      // If there is accumulated pre-header text, create an implicit intro step
      // so it isn't silently dropped when the first real step begins.
      if (!sawFirstHeader && paragraphBuf.isNotEmpty) {
        final introText = paragraphBuf.toString().trimRight();
        if (introText.isNotEmpty) {
          final introStep = GuideStep(number: 0, title: '', blocks: [
            GuideBlockParagraph(introText),
          ]);
          steps.add(introStep);
          current = introStep;
        }
        paragraphBuf.clear();
      }
      sawFirstHeader = true;
      flushParagraph();
      closeFence();
      final numMatch = RegExp(r'\d+').firstMatch(headerMatch.group(0) ?? '');
      final number = numMatch != null
          ? int.tryParse(numMatch.group(0)!) ?? steps.length + 1
          : steps.length + 1;
      final title = headerMatch.group(1)!.trim();
      current = GuideStep(number: number, title: title, blocks: []);
      steps.add(current);
      expectingExpectedOutput = false;
      continue;
    }

    // Ordered list item: "1. text" or "1) text"
    final orderedMatch = RegExp(r'^\s*\d+[\.\)]\s+(.+)$').firstMatch(line);
    if (orderedMatch != null && current != null) {
      flushParagraph();
      final idxStr = orderedMatch.group(0)!.replaceAll(RegExp(r'[\.\)]\s+.+$'), '');
      final idx = int.tryParse(idxStr.trim());
      current.blocks.add(GuideBlockListItem(
        ordered: true,
        index: idx,
        text: orderedMatch.group(1)!.trim(),
      ));
      continue;
    }

    // Bullet item: "- text" or "* text"
    final bulletMatch = RegExp(r'^\s*[-*]\s+(.+)$').firstMatch(line);
    if (bulletMatch != null && current != null) {
      flushParagraph();
      current.blocks.add(GuideBlockListItem(
        ordered: false,
        text: bulletMatch.group(1)!.trim(),
      ));
      continue;
    }

    // Regular text → accumulate as paragraph. We accumulate regardless of
    // whether current is set: if no step header was ever seen, the accumulated
    // text is emitted as a single implicit step after the loop.
    if (paragraphBuf.isNotEmpty) paragraphBuf.writeln(line);
    else paragraphBuf.write(line);
  }

  // Flush anything still pending
  // Note: flushParagraph() only writes to `current` which may be null for
  // garbage-input without any step header. We handle that case separately below.
  closeFence();

  // If we never saw a step header but have accumulated text, wrap it in a
  // single implicit step so garbage input still produces output instead of [].
  if (current == null && paragraphBuf.isNotEmpty) {
    final fallback = GuideStep(number: 1, title: '', blocks: [
      GuideBlockParagraph(paragraphBuf.toString().trimRight()),
    ]);
    steps.add(fallback);
  } else {
    // current exists — flush remaining paragraph into it.
    final text = paragraphBuf.toString().trimRight();
    if (text.isNotEmpty && current != null) {
      current.blocks.add(GuideBlockParagraph(text));
    }
  }

  // Remove only the synthetic intro step (empty title AND no blocks).
  // Real steps are always kept even if they have zero body blocks — a step
  // header alone is a valid (if sparse) guide entry.
  steps.removeWhere((s) => s.title.isEmpty && s.blocks.isEmpty);
  return steps;
}
