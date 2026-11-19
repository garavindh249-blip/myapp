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

class _RunGuideSectionState extends State<RunGuideSection>
    with SingleTickerProviderStateMixin {
  bool _expanded = false;
  int _activeOs = 0; // 0 = Windows, 1 = Linux

  late final AnimationController _animController;
  late final Animation<double> _heightAnim;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );
    _heightAnim = CurvedAnimation(
      parent: _animController,
      curve: Curves.easeInOut,
    );
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  List<GuideStep> get _parsedWindows => parseRunGuide(widget.runGuideWindows);
  List<GuideStep> get _parsedLinux => parseRunGuide(widget.runGuideLinux);
  bool get _hasBoth => _parsedWindows.isNotEmpty && _parsedLinux.isNotEmpty;
  bool get _hasAny => _parsedWindows.isNotEmpty || _parsedLinux.isNotEmpty;

  void _toggleExpand() {
    setState(() {
      _expanded = !_expanded;
      if (_expanded) _animController.forward();
      else _animController.reverse();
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
                      const SizedBox(height: 6),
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
                  height: 24,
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
        const SizedBox(height: 4),
      ];
    }
    if (block is GuideBlockListItem) {
      return [
        Padding(
          padding: const EdgeInsets.only(left: 8, bottom: 2),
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
        Stack(
          children: [
            Container(
              constraints: const BoxConstraints(maxWidth: double.infinity),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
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
        const SizedBox(height: 6),
      ];
    }
    if (block is GuideBlockExpectedOutput) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Expected output',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSecondaryContainer,
                    fontWeight: FontWeight.w600,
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
          ),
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
        const SizedBox(height: 6),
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
        // Collapsed header — fixed 48dp, single-line title + subtitle
        InkWell(
          onTap: _toggleExpand,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                const SizedBox(width: 4),
                Icon(Icons.terminal, size: 22, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Wrap title so it shrinks when text scale makes it too tall.
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                'How to run this project',
                                maxLines: 1,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.bold),
                              ),
                            ),
                            const SizedBox(height: 1),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                subtitle,
                                maxLines: 1,
                                style: const TextStyle(fontSize: 10, color: Colors.grey),
                              ),
                            ),
                          ],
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
        // Expanded body — scrollable so it never overflows vertically
        SizeTransition(
          sizeFactor: _heightAnim,
          axisAlignment: -1.0,
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: SingleChildScrollView(
              physics: const NeverScrollableScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_hasBoth) ...[
                    SegmentedButton<int>(
                      segments: const [
                        ButtonSegment<int>(
                          value: 0,
                          label: Text('Windows', style: TextStyle(fontSize: 12)),
                        ),
                        ButtonSegment<int>(
                          value: 1,
                          label: Text('Linux', style: TextStyle(fontSize: 12)),
                        ),
                      ],
                      selected: {_activeOs},
                      onSelectionChanged: (set) {
                        if (set.isNotEmpty) setState(() => _activeOs = set.first);
                      },
                      style: ButtonStyle(
                        minimumSize: MaterialStateProperty.all(const Size(48, 36)),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  _buildSteps(
                    _activeOs == 0 ? _parsedWindows : _parsedLinux,
                    context,
                  ),
                  const SizedBox(height: 8),
                  if (widget.onMessageUs != null) ...[
                    TextButton.icon(
                      onPressed: () => widget.onMessageUs!(context, null),
                      icon: const Icon(Icons.chat_bubble_outline, size: 16),
                      label: const Text('Stuck? Message us'),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 48),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
