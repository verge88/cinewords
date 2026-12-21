import 'package:flutter/material.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

/// Follows timed text without starting a long animated transition on a seek.
class FollowingReplicaList extends StatefulWidget {
  const FollowingReplicaList({
    super.key,
    required this.itemCount,
    required this.activeIndex,
    required this.itemBuilder,
    this.padding,
    this.contentKey,
  });

  final int itemCount;
  final int? activeIndex;
  final IndexedWidgetBuilder itemBuilder;
  final EdgeInsets? padding;

  /// Include all row inputs except the active index to reuse unchanged rows.
  final Object? contentKey;

  @override
  State<FollowingReplicaList> createState() => _FollowingReplicaListState();
}

class _FollowingReplicaListState extends State<FollowingReplicaList> {
  final _controller = ItemScrollController();
  final _positions = ItemPositionsListener.create();
  bool _queued = false;
  int? _lastTarget;

  int? get _target {
    final index = widget.activeIndex;
    return index != null && index >= 0 && index < widget.itemCount
        ? index
        : null;
  }

  @override
  void initState() {
    super.initState();
    _lastTarget = _target;
  }

  @override
  void didUpdateWidget(covariant FollowingReplicaList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_queued ||
        _target == null ||
        (widget.activeIndex == oldWidget.activeIndex &&
            widget.itemCount == oldWidget.itemCount &&
            widget.contentKey == oldWidget.contentKey)) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (!mounted || !_controller.isAttached) return;
      final index = _target;
      if (index == null) return;
      final previous = _lastTarget;
      _lastTarget = index;
      final visible = _positions.itemPositions.value
          .where((p) => p.index == index)
          .firstOrNull;
      if (visible == null || previous == null || (index - previous).abs() > 1) {
        _controller.jumpTo(index: index, alignment: index == 0 ? 0 : .18);
        return;
      }
      // Leave space for the next line. Avoid re-centering every short cue.
      if (visible.itemLeadingEdge >= 0 && visible.itemTrailingEdge <= .62)
        return;
      _controller.scrollTo(
        index: index,
        alignment: index == 0 ? 0 : .18,
        duration: const Duration(milliseconds: 115),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) => ScrollablePositionedList.builder(
        padding: widget.padding ??
            EdgeInsets.only(bottom: 96 + MediaQuery.paddingOf(context).bottom),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: widget.itemCount,
        itemBuilder: (context, index) => _ReplicaRow(
            index: index,
            active: index == _target,
            contentKey: widget.contentKey,
            builder: widget.itemBuilder),
        itemScrollController: _controller,
        itemPositionsListener: _positions,
        initialScrollIndex: _target ?? 0,
        initialAlignment: (_target ?? 0) == 0 ? 0 : .18,
      );
}

// Cache only mounted rows, including their word recognizers. Dependencies such
// as theme, locale and text scale still invalidate the row normally.
class _ReplicaRow extends StatefulWidget {
  const _ReplicaRow(
      {required this.index,
      required this.active,
      required this.contentKey,
      required this.builder});
  final int index;
  final bool active;
  final Object? contentKey;
  final IndexedWidgetBuilder builder;
  @override
  State<_ReplicaRow> createState() => _ReplicaRowState();
}

class _ReplicaRowState extends State<_ReplicaRow> {
  Widget? _child;

  @override
  void didUpdateWidget(_ReplicaRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.contentKey == null ||
        oldWidget.index != widget.index ||
        oldWidget.active != widget.active ||
        oldWidget.contentKey != widget.contentKey) {
      _child = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _child = null;
  }

  @override
  Widget build(BuildContext context) =>
      _child ??= widget.builder(context, widget.index);
}
