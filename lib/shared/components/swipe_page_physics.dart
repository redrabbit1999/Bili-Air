import 'package:flutter/widgets.dart';

// 共享横向分页滑动回弹物理：按拖动距离与速度阈值切换相邻页，首尾不循环并回弹到边界页。
// 配合 pageSnapping: false 使用，需在横向滚动开始时更新 startIndex 记录拖拽起始页。

class SwipePagePhysics extends ScrollPhysics {
  const SwipePagePhysics({
    required this.startIndex,
    required this.pageCount,
    super.parent,
  });

  final int Function() startIndex;
  final int pageCount;

  @override
  SwipePagePhysics applyTo(ScrollPhysics? ancestor) => SwipePagePhysics(
    startIndex: startIndex,
    pageCount: pageCount,
    parent: buildParent(ancestor),
  );

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if ((velocity <= 0 && position.pixels <= position.minScrollExtent) ||
        (velocity >= 0 && position.pixels >= position.maxScrollExtent)) {
      return super.createBallisticSimulation(position, velocity);
    }
    final start = startIndex() * position.viewportDimension;
    final distance = position.pixels - start;
    final direction = velocity.abs() >= 400 ? velocity : distance;
    final targetIndex =
        (startIndex() +
                (distance.abs() >= 60 || velocity.abs() >= 400
                    ? direction.sign.toInt()
                    : 0))
            .clamp(0, pageCount - 1);
    final target = targetIndex * position.viewportDimension;
    if ((target - position.pixels).abs() < toleranceFor(position).distance &&
        velocity.abs() < toleranceFor(position).velocity) {
      return null;
    }
    return ScrollSpringSimulation(
      spring,
      position.pixels,
      target,
      velocity,
      tolerance: toleranceFor(position),
    );
  }
}
