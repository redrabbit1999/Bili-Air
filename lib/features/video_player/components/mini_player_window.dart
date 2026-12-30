import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../theme/app_theme.dart';
import '../services/media_playback_controller.dart';
import 'playback_spinner.dart';

// 应用内小窗画面与控件层，点击切换控件显隐，播放时自动隐藏，左上角关闭、右上角返回视频详情页，缓冲时在画面中央显示加载指示。
class MiniPlayerWindow extends StatefulWidget {
  const MiniPlayerWindow({
    super.key,
    required this.controller,
    required this.advancing,
    required this.errorMessage,
    required this.onClose,
    required this.onRestore,
    required this.onPlay,
    required this.onPause,
    required this.onPanUpdate,
  });
  final MediaPlaybackController controller;
  final bool advancing;
  final String? errorMessage;
  final VoidCallback onClose, onRestore, onPlay, onPause;
  final GestureDragUpdateCallback onPanUpdate;
  @override
  State<MiniPlayerWindow> createState() => _MiniPlayerWindowState();
}

class _MiniPlayerWindowState extends State<MiniPlayerWindow> {
  static const _hideDelay = Duration(seconds: 3);
  Timer? _hideTimer;
  late bool _lastPlaying, _controlsVisible;
  @override
  void initState() {
    super.initState();
    _lastPlaying = widget.controller.value.isPlaying;
    _controlsVisible = !_lastPlaying;
    widget.controller.addListener(_onPlaybackChanged);
  }

  @override
  void didUpdateWidget(covariant MiniPlayerWindow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.controller, widget.controller)) return;
    oldWidget.controller.removeListener(_onPlaybackChanged);
    widget.controller.addListener(_onPlaybackChanged);
    _hideTimer?.cancel();
    _lastPlaying = widget.controller.value.isPlaying;
    _controlsVisible = !_lastPlaying;
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    widget.controller.removeListener(_onPlaybackChanged);
    super.dispose();
  }

  void _onPlaybackChanged() {
    final playing = widget.controller.value.isPlaying;
    if (playing == _lastPlaying) return;
    _lastPlaying = playing;
    if (playing) return _scheduleHide();
    _hideTimer?.cancel();
    if (!_controlsVisible && mounted) setState(() => _controlsVisible = true);
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_controlsVisible || !widget.controller.value.isPlaying) return;
    _hideTimer = Timer(_hideDelay, () {
      if (mounted && widget.controller.value.isPlaying) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _toggleControls() {
    _hideTimer?.cancel();
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHide();
  }

  Widget _cornerButton(String tooltip, IconData icon, VoidCallback onPressed) =>
      IconButton(
        tooltip: tooltip,
        color: Colors.white,
        iconSize: 20,
        onPressed: onPressed,
        icon: Icon(icon),
      );
  @override
  Widget build(BuildContext context) {
    final controller = widget.controller,
        visible = _controlsVisible,
        error = widget.errorMessage;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _toggleControls,
      onPanUpdate: widget.onPanUpdate,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Center(
            child: AspectRatio(
              aspectRatio: controller.value.aspectRatio,
              child: PlaybackVideoView(controller),
            ),
          ),
          if (visible)
            Positioned.fill(
              child: IgnorePointer(
                child: ColoredBox(color: Colors.black.withValues(alpha: 0.22)),
              ),
            ),
          if (!widget.advancing)
            Positioned.fill(
              child: IgnorePointer(
                child: ValueListenableBuilder<PlaybackValue>(
                  valueListenable: controller,
                  builder: (context, value, _) => value.isBuffering
                      ? const Center(child: PlaybackSpinner())
                      : const SizedBox.shrink(),
                ),
              ),
            ),
          if (widget.advancing)
            const PlaybackSpinner()
          else if (visible)
            ValueListenableBuilder<PlaybackValue>(
              valueListenable: controller,
              builder: (context, value, _) => IconButton(
                tooltip: value.isPlaying ? '暂停小窗' : '播放小窗',
                color: Colors.white,
                onPressed: value.isPlaying ? widget.onPause : widget.onPlay,
                icon: Icon(
                  value.isPlaying ? Icons.pause_circle : Icons.play_circle,
                ),
              ),
            ),
          if (visible) ...[
            Positioned(
              left: 0,
              top: 0,
              child: _cornerButton('关闭小窗', Icons.close, widget.onClose),
            ),
            Positioned(
              right: 0,
              top: 0,
              child: _cornerButton(
                '返回视频详情页',
                Icons.north_east,
                widget.onRestore,
              ),
            ),
          ],
          if (error != null)
            Positioned(
              left: 4,
              right: 4,
              bottom: 4,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 1,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        error,
                        maxLines: 1,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: AppTheme.captionSize,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
