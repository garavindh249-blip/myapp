import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../utils/run_guide_parser.dart';

/// A collapsible section that renders an owner-written run-guide as a
/// step-by-step visual stepper. Hidden (SizedBox.shrink) when neither guide
/// string contains parseable steps.
///
/// Accepts two raw-string inputs ([runGuideWindows] and [runGuideLinux]).
/// When both are present a [SegmentedButton] lets the user switch between
/// OS guides; with only one guide the switcher is omitted.
class RunGuideSection extends StatefulWidget {
  final String runGuideWindows;
  final String runGuideLinux;
  /// Callback to open the chat for this project. Receives [context] and an
  /// optional ref (nullable to avoid pulling in riverpod as a test dependency).
  final void Function(BuildContext context, Object? ref)? onMessageUs;

  const RunGuideSection({
    super.key,
    required this.runGuideWindows,
    required this.runGuideLinux,
    this.onMessageUs,
  });

  @override
  State<RunGuideSection> createState() => _RunGuideSectionState();
}

class _RunGuideSectionState extends State<RunGuideSection> {
  bool _expanded = false;
  int _activeOs = 0; // 0 = Windows, 1 = Linux

  List<GuideStep> get _parsedWindows => parseRunGuide(widget.runGuideWindows);
  List<GuideStep> get _parsedLinux => parseRunGuide(widget.runGuideLinux);
  bool get _hasBoth => _parsedWindows.isNotEmpty && _parsedLinux.isNotEmpty;
  bool get _hasAny => _parsedWindows.isNotEmpty || _parsedLinux.isNotEmpty;

  void _toggleExpand() {
    setState(() {
      _expanded = !_expanded;
    });
  }

  Future<void> _copyCode(String code, BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Copied'),
        duration: Duration(milliseconds: 1500),
      ),
    );
  }

  Widget _buildSteps(List<GuideStep> steps, BuildContext context) {
    if (steps.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: steps.asMap().entries.map((entry) {
        final idx = entry.key;
        final step = entry.value;
        final isLast = idx == steps.length - 1;
        return Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      '${step.number}',
                      style: TextStyle(
                        color: scheme.onPrimaryContainer,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        step.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                      const SizedBox(height: 4),
                      ...step.blocks.expand((block) =>
                          _buildBlock(block, context, scheme)),
                    ],
                  ),
                ),
              ],
            ),
            if (!isLast)
              Padding(
                padding: const EdgeInsets.only(left: 13),
                child: Container(
                  width: 2,
                  height: 10,
                  color: scheme.outlineVariant,
                ),
              ),
          ],
        );
      }).toList(),
    );
  }

  List<Widget> _buildBlock(
    GuideBlock block,
    BuildContext context,
    ColorScheme scheme,
  ) {
    if (block is GuideBlockParagraph) {
      return [
        SelectionArea(
          child: Text(
            block.text,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 8),
      ];
    }
    if (block is GuideBlockListItem) {
      return [
        Padding(
          padding: const EdgeInsets.only(left: 8, bottom: 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 22,
                child: Text(
                  block.ordered ? '${block.index ?? 0}.' : '•',
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 14,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: SelectionArea(
                  child: Text(
                    block.text,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ];
    }
    if (block is GuideBlockCode) {
      return [
        Container(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: scheme.outlineVariant, width: 1),
          ),
          child: Stack(
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: double.infinity),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: SelectionArea(
                      child: Text(
                        block.content,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 4,
                right: 4,
                child: Material(
                  color: Colors.transparent,
                  child: IconButton(
                    icon: Icon(Icons.copy, size: 18, color: scheme.onSurfaceVariant),
                    tooltip: 'Copy',
                    onPressed: () => _copyCode(block.content, context),
                    padding: const EdgeInsets.all(4),
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
      ];
    }
    if (block is GuideBlockExpectedOutput) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 4),
          child: Row(
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'Expected output',
                    style: TextStyle(
                      fontSize: 12,
                      color: scheme.onSecondaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: scheme.outlineVariant, width: 1),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: double.infinity),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SelectionArea(
                  child: Text(
                    block.content,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
      ];
    }
    return [];
  }

  @override
  Widget build(BuildContext context) {
    if (!_hasAny) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final subtitle = _hasBoth
        ? 'Windows & Ubuntu / Linux'
        : _parsedWindows.isNotEmpty
            ? 'For Windows'
            : 'For Ubuntu / Linux';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Collapsed header — fixed 52dp, single-line title + subtitle using Column with Flexible and maxLines
        InkWell(
          onTap: _toggleExpand,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 52,
            child: Row(
              children: [
                const SizedBox(width: 4),
                Icon(Icons.terminal, size: 22, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          'How to run this project',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ),
                      Flexible(
                        child: Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  _expanded ? Icons.expand_less : Icons.expand_more,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
              ],
            ),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeInOut,
          alignment: Alignment.topCenter,
          clipBehavior: Clip.antiAlias,
          child: _expanded
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 12),
                    if (_hasBoth) ...[
                      Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: SegmentedButton<int>(
                            segments: const [
                              ButtonSegment(value: 0, label: Text('Windows')),
                              ButtonSegment(value: 1, label: Text('Linux')),
                            ],
                            selected: {_activeOs},
                            onSelectionChanged: (val) => setState(() => _activeOs = val.first),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    _buildSteps(_activeOs == 0 ? _parsedWindows : _parsedLinux, context),
                    if (widget.onMessageUs != null) ...[
                      const SizedBox(height: 16),
                      Center(
                        child: OutlinedButton.icon(
                          onPressed: () => widget.onMessageUs!(context, null),
                          icon: const Icon(Icons.chat_bubble_outline, size: 16),
                          label: const Text('Message owner about setup'),
                        ),
                      ),
                    ],
                  ],
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}
