import 'package:flutter/material.dart';

/// An [IndexedStack] that builds a child only after it has been selected once.
///
/// A hub's sub-options are not routes, so the shell keeps every bottom tab
/// alive with an [IndexedStack]. Using a plain [IndexedStack] inside a hub
/// would eagerly build every sub-option too, which would start Firestore
/// listeners for Saved, Purchases and Notifications before the user ever opens
/// them. [LazyIndexedStack] keeps the same state-retention guarantee while
/// deferring those listeners until the sub-option is first shown.
class LazyIndexedStack extends StatefulWidget {
  const LazyIndexedStack({
    super.key,
    required this.index,
    required this.children,
  });

  final int index;
  final List<Widget> children;

  @override
  State<LazyIndexedStack> createState() => _LazyIndexedStackState();
}

class _LazyIndexedStackState extends State<LazyIndexedStack> {
  /// The first tab is always built, so the hub never opens blank.
  late final Set<int> _visited = {widget.index};

  @override
  void didUpdateWidget(LazyIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) _visited.add(widget.index);
  }

  @override
  Widget build(BuildContext context) {
    return IndexedStack(
      index: widget.index,
      children: [
        for (var i = 0; i < widget.children.length; i++)
          if (_visited.contains(i))
            widget.children[i]
          else
            const SizedBox.shrink(),
      ],
    );
  }
}
