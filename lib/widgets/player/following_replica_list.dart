import 'dart:async';

import 'package:flutter/material.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

/// Follows timed text with only one local animation at a time. Distant
/// seeks jump directly instead of constructing a second scrolling viewport.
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
  late final ValueNotifier<int?> _active;
  Widget? _list;
  bool _queued = false;
  bool _animating = false;
  int _scrollEpoch = 0;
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
    _active = ValueNotifier(_target);
    _lastTarget = _target;
  }

  @override
  void didUpdateWidget(covariant FollowingReplicaList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final contentChanged = widget.contentKey == null ||
        widget.contentKey != oldWidget.contentKey ||
        widget.itemCount != oldWidget.itemCount ||
        widget.padding != oldWidget.padding;
    if (contentChanged) _list = null;
    _active.value = _target;
    if (_target != null &&
        (contentChanged || widget.activeIndex != oldWidget.activeIndex)) {
      _scheduleFollow();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _list = null;
  }

  void _scheduleFollow() {
    if (_queued) return;
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (mounted && _controller.isAttached) _follow();
    });
  }

  void _follow() {
    final index = _target;
    if (index == null) return;
    final previous = _lastTarget;
    final visible = _positions.itemPositions.value
        .where((p) => p.index == index)
        .firstOrNull;
    final far =
        previous == null || (index - previous).abs() > 1 || visible == null;
    if (far) {
      // Cancels the current animation when the user seeks or changes tracks.
      _scrollEpoch++;
      _animating = false;
      _lastTarget = index;
      _controller.jumpTo(index: index, alignment: index == 0 ? 0 : .18);
      return;
    }
    // A dense sequence of cues can arrive during an animation. Keep only the
    // latest target; never start concurrent animations for adjacent cues.
    if (_animating) return;
    _lastTarget = index;
    if (visible.itemLeadingEdge >= 0 && visible.itemTrailingEdge <= .78) {
      return;
    }
    _animating = true;
    final epoch = ++_scrollEpoch;
    unawaited(_animate(index, epoch));
  }

  Future<void> _animate(int index, int epoch) async {
    try {
      await _controller.scrollTo(
        index: index,
        alignment: index == 0 ? 0 : .18,
        duration: const Duration(milliseconds: 125),
        curve: Curves.easeOutCubic,
      );
    } finally {
      if (mounted && epoch == _scrollEpoch) {
        _animating = false;
        if (_target != null && _target != _lastTarget) {
          _scheduleFollow();
          WidgetsBinding.instance.ensureVisualUpdate();
        }
      }
    }
  }

  @override
  void dispose() {
    _scrollEpoch++;
    _active.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _list ??= RepaintBoundary(
        child: ScrollablePositionedList.builder(
          padding: widget.padding ??
              EdgeInsets.only(
                  bottom: 96 + MediaQuery.paddingOf(context).bottom),
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: widget.itemCount,
          itemBuilder: (context, index) => _ReplicaRow(
              index: index,
              active: _active,
              contentKey: widget.contentKey,
              builder: (ctx, i) => widget.itemBuilder(ctx, i)),
          itemScrollController: _controller,
          itemPositionsListener: _positions,
          initialScrollIndex: _target ?? 0,
          initialAlignment: (_target ?? 0) == 0 ? 0 : .18,
        ),
      );
}

/// Only the previously active and newly active rows rebuild on a cue change.
class _ReplicaRow extends StatefulWidget {
  const _ReplicaRow(
      {required this.index,
      required this.active,
      required this.contentKey,
      required this.builder});
  final int index;
  final ValueNotifier<int?> active;
  final Object? contentKey;
  final IndexedWidgetBuilder builder;
  @override
  State<_ReplicaRow> createState() => _ReplicaRowState();
}

class _ReplicaRowState extends State<_ReplicaRow> {
  Widget? _child;
  late bool _isActive;

  @override
  void initState() {
    super.initState();
    _isActive = widget.active.value == widget.index;
    widget.active.addListener(_activeChanged);
  }

  void _activeChanged() {
    final next = widget.active.value == widget.index;
    if (_isActive == next) return;
    setState(() {
      _isActive = next;
      _child = null;
    });
  }

  @override
  void didUpdateWidget(_ReplicaRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      oldWidget.active.removeListener(_activeChanged);
      widget.active.addListener(_activeChanged);
    }
    _isActive = widget.active.value == widget.index;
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
  void dispose() {
    widget.active.removeListener(_activeChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _child ??= widget.builder(context, widget.index);
}
