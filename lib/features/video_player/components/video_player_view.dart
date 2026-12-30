import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../errors/app_error.dart';
import '../../../shared/components/error_message.dart';
import '../../../shared/screen_orientation.dart';
import '../../../theme/app_colors.dart';
import '../../settings/playback_settings.dart';
import '../mini_player.dart';
import '../mini_player_playback.dart';
import '../services/media_playback_controller.dart';
import '../services/video_service.dart';
import '../services/playback_candidates.dart';
import 'rounded_video_seek_bar.dart';
import 'video_player_settings_menu.dart';

part 'video_player_view_playback.dart';
part 'video_player_view_fullscreen.dart';
part 'video_player_view_controls.dart';

// 播放器核心视图：承载播放状态字段与生命周期/公开控制接口，播放加载逻辑、全屏与手势方向策略、控制栏 UI 分别拆分在同目录 part 文件中，统一以倍速按钮作为播放速度入口；窄屏固定 16:9 外框，宽屏分栏时可撑满父级约束。

const int minPlaybackSpeedSteps = 2, maxPlaybackSpeedSteps = 16;
int clampPlaybackSpeed(int steps) =>
    steps.clamp(minPlaybackSpeedSteps, maxPlaybackSpeedSteps);
// 宽/窄屏共用的倍速快捷入口预设档位。
const List<int> _presetSpeedSteps = [2, 3, 4, 5, 6, 8, 12, 16];
const _playerTimeStyle = TextStyle(
  height: 1.0,
  fontSize: 12.0,
  color: AppColors.white,
  fontFeatures: [FontFeature.tabularFigures()],
);

// 影响布局与交互的低频状态快照，过滤进度/缓冲推进带来的高频重建。
typedef _PlayerLayoutSnapshot = ({
  MediaPlaybackController? controller,
  bool hasError,
  double? aspectRatio,
});

class VideoPlayerView extends StatefulWidget {
  const VideoPlayerView({
    super.key,
    required this.bvid,
    required this.cid,
    required this.service,
    this.autoFullscreenInLandscape = true,
    this.onPlaybackStarted,
    this.onPlaybackCompleted,
    this.onClose,
    this.titleBarControls = false,
    this.onMiniPlayerReadyChanged,
    this.miniPlayerPlayback,
    this.fillAvailable = false,
    this.initialAspectRatio,
    this.positionNotifier,
  });

  final String bvid;
  final int cid;
  final VideoService service;
  final bool autoFullscreenInLandscape; // 分屏下关闭横屏自动全屏。
  final VoidCallback? onPlaybackStarted;
  final VoidCallback? onPlaybackCompleted; // 自然播完时回调一次，用于自动切换下一集。
  final VoidCallback? onClose;
  final bool titleBarControls; // macOS 标题栏承载关闭和小窗按钮，画面内不重复显示。
  final ValueChanged<bool>? onMiniPlayerReadyChanged;
  final MiniPlayerPlayback? miniPlayerPlayback; // 交接给小窗会话以延续自动播放。
  final bool fillAvailable; // true 时撑满父级约束（B 站宽屏分栏），否则固定 16:9。
  final double? initialAspectRatio; // 元数据预判宽高比，用于就绪前识别竖版视频。
  final ValueNotifier<Duration>?
  positionNotifier; // 可选的播放进度通知器，供弹幕列表等外部面板低开销监听。

  @override
  State<VideoPlayerView> createState() => VideoPlayerViewState();
}

class VideoPlayerViewState extends State<VideoPlayerView>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  MediaPlaybackController? _controller;
  late final VoidCallback _playerListener = _onPlayerChanged;
  void _onPlayerChanged() => _handlePlayerChanged(this);
  AppError? _playbackError;
  OverlayEntry? _fullscreenOverlay;
  final _fullscreenFocus = FocusScopeNode();
  Future<void>? _relatedRelease;
  Future<void> _orientationQueue = Future.value();
  Orientation? _lastOrientation;
  Offset? _miniDragStart;
  Duration _lastPlaybackPosition = Duration.zero;
  Size _lastVideoSize = Size.zero;
  int _generation = 0, _speedQuarterSteps = 4;
  int? _miniDragPointer, _miniDragGeneration;
  int _preferredQualityHeight = PlaybackSettings.defaultQuality;
  int _seekSeconds =
      PlaybackSettings.cachedSeekSeconds ?? PlaybackSettings.defaultSeekSeconds;
  bool _loading = true, _shouldPlay = true, _qualityInitialized = false;
  bool _recordedPlayback = false, _completionReported = false;
  bool _reportedRuntimeError = false, _relatedSuspended = false;
  bool _speedInitialized = false, _changingSpeed = false;
  bool _pendingInitialSpeed = false, _miniPlayerReady = false;
  bool _portraitVideoLocked = false,
      _landscapeOrientationLocked = false,
      _returningToPortrait = false;
  bool _portraitFullscreenLocked = false, _resumeAfterBackground = false;
  bool _deferredForMiniPlayer = false;
  double _volume = 1, _lastAudibleVolume = 1;
  _PlayerLayoutSnapshot? _layoutSnapshot;
  // media_kit 控件子树以 const 方式缓存，动态显示值通过 notifier 通知控件刷新。
  final ValueNotifier<int> _speedStepsNotifier = ValueNotifier<int>(4);
  final ValueNotifier<double> _volumeNotifier = ValueNotifier<double>(1);
  static const _fullscreenChannel = MethodChannel('bilibili/video_fullscreen');
  static const double _volumeShortcutStep = 0.05;

  // 优先使用 media_kit 实时画面正尺寸，其次用元数据预判值，最后回退 16:9。
  double get _effectiveAspectRatio {
    final v = _controller?.value, s = v?.size;
    if (v != null &&
        !v.hasError &&
        s != null &&
        s.width > 0 &&
        s.height > 0 &&
        s.width.isFinite &&
        s.height.isFinite) {
      return s.width / s.height;
    }
    final i = widget.initialAspectRatio;
    return i != null && i.isFinite && i > 0 ? i : 16 / 9;
  }

  // 宽高比小于 0.99 视为竖版视频，避免 1:1 被误判；小窗/原生全屏与系统画中画按平台区分。
  bool get _isPortraitVideo => _effectiveAspectRatio < 0.99;
  bool get _usesNativeFullscreen =>
      defaultTargetPlatform == TargetPlatform.macOS;
  bool get _usesSystemPictureInPicture =>
      defaultTargetPlatform == TargetPlatform.iOS;
  bool get _usesMiniPlayer =>
      _usesSystemPictureInPicture || _usesNativeFullscreen;
  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    miniPlayer.addPagePauseCallback(_pauseForMiniPlayer);
    _syncPortraitVideoOrientationLock(this);
    _load(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_usesSystemPictureInPicture || _lastOrientation != null) return;
    final orientation = MediaQuery.orientationOf(context);
    if (orientation != Orientation.landscape) {
      _lastOrientation = orientation;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _lastOrientation == null) {
        _handleOrientationChange(this, MediaQuery.orientationOf(context));
      }
    });
  }

  @override
  void didChangeMetrics() {
    if (!_usesSystemPictureInPicture) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _handleOrientationChange(this, MediaQuery.orientationOf(context));
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (!_usesSystemPictureInPicture || controller == null) return;
    if (state == AppLifecycleState.paused) {
      _resumeAfterBackground = controller.value.isPlaying;
      if (_resumeAfterBackground) {
        unawaited(_guardPlayback(controller.pause, '暂停后台视频'));
      }
    } else if (state == AppLifecycleState.resumed && _resumeAfterBackground) {
      _resumeAfterBackground = false;
      if (_shouldPlay) unawaited(_guardPlayback(controller.play, '恢复前台视频'));
    }
  }

  @override
  void didUpdateWidget(covariant VideoPlayerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bvid != widget.bvid ||
        oldWidget.cid != widget.cid ||
        oldWidget.initialAspectRatio != widget.initialAspectRatio) {
      _syncPortraitVideoOrientationLock(this);
    }
    if (oldWidget.bvid == widget.bvid &&
        oldWidget.cid == widget.cid &&
        oldWidget.service == widget.service) {
      return;
    }
    _shouldPlay = true;
    _relatedSuspended = false;
    _deferredForMiniPlayer = false;
    if (oldWidget.bvid != widget.bvid) {
      _recordedPlayback = false;
      _speedInitialized = false;
    }
    _load(this);
  }

  void pause() {
    _shouldPlay = false;
    _controller?.pause();
  }

  void enterMiniPlayer() => _openMiniPlayer(this, animateFromPlayer: true);

  void suspendForRelatedVideo() {
    _shouldPlay = false;
    if (_relatedSuspended) return;
    final controller = _controller;
    if (controller == null && !_loading) return;
    _relatedSuspended = true;
    _generation++;
    _resumeAfterBackground = false;
    if (controller != null) {
      final value = controller.value;
      if (value.isInitialized && !value.hasError) {
        _lastPlaybackPosition = value.position;
      }
      controller.removeListener(_playerListener);
    }
    _controller = null;
    _resetPlayerTransient(loading: true);
    _relatedRelease = controller == null
        ? Future<void>.value()
        : disposePlaybackController(controller, '释放播放器');
  }

  Future<void> resumeAfterRelatedVideo() async {
    await _relatedRelease;
    if (!mounted ||
        !_relatedSuspended ||
        !(ModalRoute.of(context)?.isCurrent ?? true)) {
      return;
    }
    _relatedSuspended = false;
    _relatedRelease = null;
    // 返回时若小窗仍在播放另一个视频，本页不拉起第二个播放器，避免 iOS 音频会话打断小窗播放。
    if (miniPlayer.controller != null &&
        miniPlayer.activeCid(widget.bvid) != widget.cid) {
      _shouldPlay = false;
      _updateState(() {
        _loading = false;
        _playbackError = null;
        _deferredForMiniPlayer = true;
      });
      return;
    }
    if (miniPlayer.controller != null) _shouldPlay = false;
    await _load(
      this,
      resumePosition: _lastPlaybackPosition,
      closeDifferentMiniPlayer: false,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    miniPlayer.removePagePauseCallback(_pauseForMiniPlayer);
    _releaseOrientationLocks(this);
    if (_returningToPortrait) _setOrientations(this, []);
    _tearDownFullscreen(this);
    _fullscreenFocus.dispose();
    _speedStepsNotifier.dispose();
    _volumeNotifier.dispose();
    _generation++;
    final controller = _controller;
    controller?.removeListener(_playerListener);
    if (controller != null) {
      unawaited(disposePlaybackController(controller, '释放播放器'));
    }
    super.dispose();
  }

  void _resetPlayerTransient({required bool loading}) {
    _updateState(() {
      _loading = loading;
      _lastVideoSize = Size.zero;
      _playbackError = null;
      _deferredForMiniPlayer = false;
      _reportedRuntimeError = false;
      _changingSpeed = false;
      _pendingInitialSpeed = false;
    });
  }

  void _updateState(VoidCallback fn) {
    setState(fn);
    _syncMiniPlayerReady(this);
  }

  void _refresh() {
    setState(() {});
    _syncMiniPlayerReady(this);
    _fullscreenOverlay?.markNeedsBuild();
  }

  void _setSpeedQuarterSteps(int steps) {
    _speedQuarterSteps = steps;
    _speedStepsNotifier.value = steps;
  }

  void _pauseForMiniPlayer() {
    final controller = _controller;
    if (controller == null) return;
    _shouldPlay = false;
    unawaited(_guardPlayback(controller.pause, '暂停页面视频'));
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final frame = _fullscreenOverlay == null
        ? _buildPlayer(this)
        : const ColoredBox(color: AppColors.black);
    // 宽屏分栏下容器与右栏等高，画面按实际比例居中；窄屏固定 16:9 外框，竖版视频左右留黑边。
    if (widget.fillAvailable) return SizedBox.expand(child: frame);
    return AspectRatio(aspectRatio: 16 / 9, child: frame);
  }
}
