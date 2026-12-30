import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

import '../../errors/app_error.dart';
import '../history/playback_history.dart';
import 'components/mini_player_window.dart';
import 'mini_player_playback.dart';
import 'playback_queue.dart';
import 'services/media_playback_controller.dart';
import 'services/playback_candidates.dart';

final miniPlayer = MiniPlayerSession();

class MiniPlayerSession extends ChangeNotifier {
  MediaPlaybackController? _controller, _listenedController;
  String? _bvid, _advanceError;
  int? _cid;
  Rect? _sourceRect;
  int _generation = 0, _openSerial = 0;
  MiniPlayerPlayback? _playback;
  bool _completionReported = false,
      _advancing = false,
      _notifyScheduled = false;
  final _pagePauseCallbacks = <VoidCallback>{};
  void Function(String bvid, int cid)? onRestore;
  void _notify() {
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      notifyListeners();
      return;
    }
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _notifyScheduled = false;
      notifyListeners();
    });
  }

  MediaPlaybackController? get controller => _controller;
  Rect? get sourceRect => _sourceRect;
  int? activeCid(String bvid) => _bvid == bvid ? _cid : null;
  int get openSerial => _openSerial;
  bool get advancing => _advancing;
  String? get advanceError => _advanceError;
  VideoRouteExtra get restoreExtra =>
      VideoRouteExtra(video: _playback?.video, queue: _playback?.queue);
  void open(
    String bvid,
    int cid,
    MediaPlaybackController controller, {
    Rect? sourceRect,
    MiniPlayerPlayback? playback,
  }) {
    close();
    _generation++;
    _openSerial++;
    _bvid = bvid;
    _cid = cid;
    _controller = controller;
    _sourceRect = sourceRect;
    _playback = playback;
    _completionReported = false;
    _advancing = false;
    _advanceError = null;
    _attachController(controller);
    _notify();
  }

  void _attachController(MediaPlaybackController controller) =>
      (_listenedController = controller).addListener(_onControllerChanged);
  void _detachController() {
    _listenedController?.removeListener(_onControllerChanged);
    _listenedController = null;
  }

  Future<void> pause() async {
    final controller = _controller;
    if (controller == null || !controller.value.isPlaying) return;
    try {
      await controller.pause();
    } catch (error) {
      AppError.from(error, playback: true).log('暂停小窗');
    }
  }

  void addPagePauseCallback(VoidCallback callback) =>
      _pagePauseCallbacks.add(callback);
  void removePagePauseCallback(VoidCallback callback) =>
      _pagePauseCallbacks.remove(callback);
  Future<void> play() async {
    final controller = _controller;
    if (controller == null) return;
    for (final pause in List<VoidCallback>.of(_pagePauseCallbacks)) {
      pause();
    }
    try {
      await controller.play();
    } catch (error) {
      AppError.from(error, playback: true).log('小窗播放');
    }
  }

  MediaPlaybackController? take(String bvid, int cid) {
    if (_bvid != bvid || _cid != cid) return null;
    final controller = _controller;
    _detachController();
    _clear();
    return controller;
  }

  void closeIfDifferent(String bvid, {int? cid}) {
    if (_controller != null &&
        (_bvid != bvid || (cid != null && _cid != cid))) {
      close();
    }
  }

  void restore() {
    if (_advancing) return;
    final bvid = _bvid, cid = _cid;
    if (bvid != null && cid != null) onRestore?.call(bvid, cid);
  }

  void close() {
    final controller = _controller;
    _detachController();
    if (controller == null && _playback == null && !_advancing) {
      _notify();
      return;
    }
    _clear();
    if (controller != null) unawaited(_disposeController(controller));
  }

  void _clear() {
    _generation++;
    _controller = null;
    _bvid = null;
    _cid = null;
    _sourceRect = null;
    _playback = null;
    _completionReported = false;
    _advancing = false;
    _advanceError = null;
    _notify();
  }

  void _onControllerChanged() {
    final controller = _controller, value = controller?.value;
    final busy =
        value == null ||
        !identical(controller, _listenedController) ||
        _completionReported ||
        _advancing;
    if (busy || !value.isInitialized || !value.isCompleted) return;
    if (kDebugMode && value.hasError) {
      debugPrint(
        '[mini_player] 播放已完成但存在 errorDescription，继续尝试连播: ${value.errorDescription}',
      );
    }
    _completionReported = true;
    unawaited(_advance());
  }

  Future<void> _advance() async {
    final current = _playback;
    if (current == null) {
      if (kDebugMode) debugPrint('[mini_player] _advance 跳过: current == null');
      return;
    }
    if (_advancing) return;
    final generation = _generation;
    _advancing = true;
    _advanceError = null;
    _notify();
    MiniPlayerNextPlayback? next;
    try {
      next = await loadNextMiniPlayerPlayback(
        current: current,
        isCancelled: () => generation != _generation,
      );
    } catch (error) {
      AppError.from(error).log('小窗自动播放下一个');
      if (generation == _generation) {
        _advancing = false;
        _advanceError = '自动播放失败';
        _notify();
      }
      return;
    }
    if (generation != _generation) {
      if (next != null) unawaited(_disposeController(next.controller));
      return;
    }
    _advancing = false;
    if (next == null) {
      if (kDebugMode) {
        debugPrint(
          '[mini_player] _advance 未找到下一个视频: bvid=${current.video.bvid} '
          'hasQueue=${current.queue != null} partIndex=${current.partIndex}/${current.parts.length} cancelled=${generation != _generation}',
        );
      }
      _notify();
      return;
    }
    final previous = _controller, nextPlayback = next.playback;
    _detachController();
    _controller = next.controller;
    _bvid = nextPlayback.video.bvid;
    _cid = nextPlayback.part.cid;
    _playback = nextPlayback;
    _completionReported = false;
    _advanceError = null;
    _sourceRect = null;
    _attachController(next.controller);
    _notify();
    if (previous != null) unawaited(_disposeController(previous));
    if (next.recordHistory) {
      unawaited(
        playbackHistory
            .record(nextPlayback.video)
            .catchError((Object error) => AppError.from(error).log('保存小窗播放历史')),
      );
    }
  }

  Future<void> _disposeController(MediaPlaybackController controller) =>
      disposePlaybackController(controller, '关闭小窗播放器');
}

class MiniPlayerHost extends StatefulWidget {
  const MiniPlayerHost({super.key, required this.child});
  final Widget child;
  @override
  State<MiniPlayerHost> createState() => _MiniPlayerHostState();
}

class _MiniPlayerHostState extends State<MiniPlayerHost>
    with SingleTickerProviderStateMixin {
  Offset? _position;
  late final OverlayEntry _entry = OverlayEntry(builder: _buildOverlay);
  late final AnimationController _transition = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: 1,
  );
  MediaPlaybackController? _previousController;
  int _lastOpenSerial = 0;
  @override
  void initState() {
    super.initState();
    miniPlayer.addListener(_onSessionChanged);
  }

  void _onSessionChanged() {
    final controller = miniPlayer.controller;
    final opened = miniPlayer.openSerial != _lastOpenSerial;
    _lastOpenSerial = miniPlayer.openSerial;
    if (identical(controller, _previousController)) return;
    _previousController = controller;
    if (opened && controller != null && miniPlayer.sourceRect != null) {
      _transition.forward(from: 0);
    } else if (controller == null) {
      _transition.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant MiniPlayerHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    _entry.markNeedsBuild();
  }

  @override
  void dispose() {
    miniPlayer.removeListener(_onSessionChanged);
    _entry.remove();
    _entry.dispose();
    _transition.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Overlay(initialEntries: [_entry]);
  Widget _buildOverlay(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([miniPlayer, _transition]),
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final controller = miniPlayer.controller;
        final width = (constraints.maxWidth * 0.62).clamp(200.0, 360.0),
            height = width * 9 / 16;
        final maxX = (constraints.maxWidth - width).clamp(0.0, double.infinity);
        final maxY = (constraints.maxHeight - height).clamp(
          0.0,
          double.infinity,
        );
        final position = _position ?? Offset(maxX - 12, maxY - 100);
        final x = position.dx.clamp(0.0, maxX),
            y = position.dy.clamp(0.0, maxY);
        final target = Rect.fromLTWH(x, y, width, height);
        final source = miniPlayer.sourceRect, box = context.findRenderObject();
        final start = source != null && box is RenderBox && box.hasSize
            ? box.globalToLocal(source.topLeft) & source.size
            : target;
        final rect = Rect.lerp(
          start,
          target,
          Curves.easeInOutCubic.transform(_transition.value),
        )!;
        return Stack(
          children: [
            widget.child,
            if (controller != null)
              Positioned(
                left: rect.left,
                top: rect.top,
                width: rect.width,
                height: rect.height,
                child: IgnorePointer(
                  ignoring: _transition.isAnimating,
                  child: Material(
                    color: Colors.black,
                    elevation: 8,
                    clipBehavior: Clip.antiAlias,
                    borderRadius: BorderRadius.circular(8),
                    child: MiniPlayerWindow(
                      key: ObjectKey(controller),
                      controller: controller,
                      advancing: miniPlayer.advancing,
                      errorMessage: miniPlayer.advanceError,
                      onClose: miniPlayer.close,
                      onRestore: miniPlayer.restore,
                      onPlay: miniPlayer.play,
                      onPause: miniPlayer.pause,
                      onPanUpdate: (details) {
                        _position = Offset(
                          (x + details.delta.dx).clamp(0.0, maxX),
                          (y + details.delta.dy).clamp(0.0, maxY),
                        );
                        _entry.markNeedsBuild();
                      },
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
