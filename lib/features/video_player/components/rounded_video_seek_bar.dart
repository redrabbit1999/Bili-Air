import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../services/media_playback_controller.dart';

// 播放器圆角进度条：自绘胶囊轨道、缓冲/已播层与拖拽圆点，替代 media_kit 内置无圆角的 SeekBar 并保持桌面端悬浮加粗交互。

class RoundedVideoSeekBar extends StatefulWidget {
  const RoundedVideoSeekBar({
    super.key,
    required this.controller,
    this.desktop = false,
    this.height = 3.0,
    this.hoverHeight = 5.0,
    this.containerHeight = 20.0,
    this.thumbSize = 12.0,
  });

  final MediaPlaybackController controller;
  final bool desktop;
  final double height;
  final double hoverHeight;
  final double containerHeight;
  final double thumbSize;

  @override
  State<RoundedVideoSeekBar> createState() => _RoundedVideoSeekBarState();
}

class _RoundedVideoSeekBarState extends State<RoundedVideoSeekBar> {
  bool _hovering = false;
  bool _dragging = false;
  double? _dragPercent;

  static const _animationDuration = Duration(milliseconds: 150);

  double _percentOf(Duration position, Duration duration) {
    if (duration <= Duration.zero) return 0.0;
    return (position.inMicroseconds / duration.inMicroseconds)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  double _bufferPercentOf(PlaybackValue value) =>
      _percentOf(value.buffered, value.duration);

  double _percentAt(double dx, double width) {
    if (width <= 0) return 0.0;
    return (dx / width).clamp(0.0, 1.0).toDouble();
  }

  void _seekToPercent(double percent, Duration duration) {
    if (duration <= Duration.zero) return;
    final target = Duration(
      microseconds: (duration.inMicroseconds * percent).round(),
    );
    unawaited(widget.controller.seekTo(target));
  }

  void _handleDragStart(DragStartDetails details, double width) {
    setState(() {
      _dragging = true;
      _dragPercent = _percentAt(details.localPosition.dx, width);
    });
  }

  void _handleDragUpdate(DragUpdateDetails details, double width) {
    setState(() => _dragPercent = _percentAt(details.localPosition.dx, width));
  }

  void _handleDragEnd() {
    final percent = _dragPercent;
    if (percent == null) return;
    final duration = widget.controller.value.duration;
    setState(() {
      _dragging = false;
      _dragPercent = null;
    });
    _seekToPercent(percent, duration);
  }

  @override
  Widget build(BuildContext context) {
    final desktop = widget.desktop;
    final active = desktop && (_hovering || _dragging);
    final trackHeight = active ? widget.hoverHeight : widget.height;
    final thumbDiameter = desktop
        ? (active ? widget.thumbSize : 0.0)
        : widget.thumbSize;
    final animation = desktop ? _animationDuration : Duration.zero;

    return Semantics(
      label: '播放进度条',
      child: SizedBox(
        height: widget.containerHeight,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return MouseRegion(
              cursor: SystemMouseCursors.click,
              onEnter: (_) {
                if (desktop && !_hovering) setState(() => _hovering = true);
              },
              onExit: (_) {
                if (desktop && _hovering) setState(() => _hovering = false);
              },
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (details) => _seekToPercent(
                  _percentAt(details.localPosition.dx, width),
                  widget.controller.value.duration,
                ),
                onHorizontalDragStart: (details) =>
                    _handleDragStart(details, width),
                onHorizontalDragUpdate: (details) =>
                    _handleDragUpdate(details, width),
                onHorizontalDragEnd: (_) => _handleDragEnd(),
                onHorizontalDragCancel: _handleDragEnd,
                child: Center(
                  child: ValueListenableBuilder<PlaybackValue>(
                    valueListenable: widget.controller,
                    builder: (context, value, _) {
                      final percent =
                          _dragPercent ??
                          _percentOf(value.position, value.duration);
                      final bufferPercent = _bufferPercentOf(value);
                      return _buildTrack(
                        width: width,
                        percent: percent,
                        bufferPercent: bufferPercent,
                        trackHeight: trackHeight,
                        thumbDiameter: thumbDiameter,
                        animation: animation,
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildTrack({
    required double width,
    required double percent,
    required double bufferPercent,
    required double trackHeight,
    required double thumbDiameter,
    required Duration animation,
  }) {
    final radius = BorderRadius.circular(trackHeight / 2);
    return SizedBox(
      width: width,
      height: widget.containerHeight,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          // 轨道外层用胶囊裁剪兜底，内部各层再各自带全圆角，任意进度下左右端都不会被裁成直角。
          ClipRRect(
            borderRadius: radius,
            child: AnimatedContainer(
              duration: animation,
              width: width,
              height: trackHeight,
              decoration: BoxDecoration(
                color: AppColors.playerSliderInactive,
                borderRadius: radius,
              ),
              child: Stack(
                children: [
                  if (bufferPercent > 0)
                    Positioned.fill(
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: bufferPercent,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: AppColors.playerSliderBuffered,
                            borderRadius: radius,
                          ),
                        ),
                      ),
                    ),
                  if (percent > 0)
                    Positioned.fill(
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: percent,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: AppColors.playerSliderActive,
                            borderRadius: radius,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          // 圆点限制在 width - thumbSize 范围内，避免进度 0/1 时溢出轨道两端。
          Positioned(
            left: (width - widget.thumbSize) * percent,
            top: 0,
            bottom: 0,
            width: widget.thumbSize,
            child: Center(
              child: AnimatedContainer(
                duration: animation,
                width: thumbDiameter,
                height: thumbDiameter,
                decoration: const BoxDecoration(
                  color: AppColors.white,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
