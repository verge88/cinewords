import 'package:flutter/material.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

/// Keeps the current subtitle visible, including after a distant seek.
class FollowingReplicaList extends StatefulWidget {
  const FollowingReplicaList({
    super.key,
    required this.itemCount,
    required this.activeIndex,
    required this.itemBuilder,
  });

  final int itemCount;
  final int? activeIndex;
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<FollowingReplicaList> createState() => _FollowingReplicaListState();
}

class _FollowingReplicaListState extends State<FollowingReplicaList> {
  final _controller = ItemScrollController();

  int? get _target {
    final index = widget.activeIndex;
    return index != null && index >= 0 && index < widget.itemCount
        ? index
        : null;
  }

  @override
  void didUpdateWidget(covariant FollowingReplicaList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.activeIndex == oldWidget.activeIndex &&
        widget.itemCount == oldWidget.itemCount) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_controller.isAttached) return;
      final index = _target;
      // Keep the previous position during gaps between spoken lines.
      if (index == null) return;
      _controller.scrollTo(
        index: index,
        alignment: 0.2,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return ScrollablePositionedList.builder(
      padding:
          EdgeInsets.only(bottom: 96 + MediaQuery.paddingOf(context).bottom),
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: widget.itemCount,
      itemBuilder: widget.itemBuilder,
      itemScrollController: _controller,
      initialScrollIndex: _target ?? 0,
      initialAlignment: _target == null ? 0 : 0.2,
    );
  }
}
