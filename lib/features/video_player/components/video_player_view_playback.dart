part of 'video_player_view.dart';

// 播放器播放链路：负责 media_kit 控制器加载与恢复、小窗交接后的延迟续播、播放状态监听、进度/完成回调、音量与倍速状态同步等核心播放逻辑。

void _resumeFromMiniPlayerDeferral(VideoPlayerViewState s) {
  unawaited(miniPlayer.pause());
  s._shouldPlay = true;
  unawaited(
    _load(
      s,
      resumePosition: s._lastPlaybackPosition,
      closeDifferentMiniPlayer: false,
    ),
  );
}

Future<void> _guardPlayback(Future<void> Function() action, String op) async {
  try {
    await action();
  } catch (e) {
    AppError.from(e, playback: true).log(op);
  }
}

void _syncMiniPlayerReady(VideoPlayerViewState s) {
  final v = s._controller?.value;
  final ready =
      s._usesMiniPlayer &&
      !s._loading &&
      s._playbackError == null &&
      !s._relatedSuspended &&
      !s._deferredForMiniPlayer &&
      v != null &&
      v.isInitialized &&
      !v.hasError;
  if (ready == s._miniPlayerReady) return;
  s._miniPlayerReady = ready;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (s.mounted) s.widget.onMiniPlayerReadyChanged?.call(ready);
  });
}

bool _isCurrent(VideoPlayerViewState s, MediaPlaybackController c) =>
    s.mounted && identical(s._controller, c);
void _showSnack(VideoPlayerViewState s, String message) =>
    ScaffoldMessenger.maybeOf(s.context)
        ?.showSnackBar(SnackBar(content: Text(message)));

// 并行读取默认倍速与清晰度、获取单个播放候选，并在超时预算内初始化播放器。
Future<void> _load(
  VideoPlayerViewState s, {
  Duration? resumePosition,
  bool closeDifferentMiniPlayer = true,
}) async {
  s._lastPlaybackPosition = resumePosition ?? Duration.zero;
  final generation = ++s._generation;
  s._resumeAfterBackground = false;
  s._completionReported = false;
  final previous = s._controller;
  s._controller = null;
  if (previous != null) {
    previous.removeListener(s._playerListener);
    unawaited(disposePlaybackController(previous, '释放播放器'));
  }
  if (!s.mounted || generation != s._generation) return;
  s._resetPlayerTransient(loading: true);
  bool active() => s.mounted && generation == s._generation;
  Future<int> loadQuality() async {
    try {
      return await PlaybackSettings().loadQuality();
    } catch (e) {
      AppError.from(e).log('读取默认清晰度');
      return PlaybackSettings.defaultQuality;
    }
  }

  Future<int> loadSeekSeconds() async {
    try {
      return await PlaybackSettings().loadSeekSeconds();
    } catch (e) {
      AppError.from(e).log('读取双击跳转秒数');
      return PlaybackSettings.defaultSeekSeconds;
    }
  }

  unawaited(
    loadSeekSeconds().then((loaded) {
      if (active() && loaded != s._seekSeconds) {
        s._seekSeconds = loaded;
        s._refresh();
      }
    }),
  );
  try {
    if (s._usesMiniPlayer) {
      if (closeDifferentMiniPlayer) {
        miniPlayer.closeIfDifferent(s.widget.bvid, cid: s.widget.cid);
      }
      final restored = miniPlayer.take(s.widget.bvid, s.widget.cid);
      if (restored != null) {
        s._controller = restored;
        // 小窗里已经播完的视频回到详情页时不再自动跳到下一个。
        s._completionReported = restored.value.isCompleted;
        restored.addListener(s._playerListener);
        s._setSpeedQuarterSteps(
          clampPlaybackSpeed((restored.value.playbackSpeed * 4).round()),
        );
        s._speedInitialized = true;
        unawaited(
          _guardPlayback(() => restored.setVolume(s._volume), '恢复播放音量'),
        );
        s._updateState(() => s._loading = false);
        return;
      }
    }
    final cachedSpeed = PlaybackSettings.cachedSpeedSteps,
        cachedQuality = PlaybackSettings.cachedQuality;
    if (!s._speedInitialized && cachedSpeed != null) {
      s._setSpeedQuarterSteps(cachedSpeed);
      s._speedInitialized = true;
    }
    if (!s._qualityInitialized && cachedQuality != null) {
      s._preferredQualityHeight = cachedQuality;
      s._qualityInitialized = true;
    }
    // 未命中缓存时提前预热；冷启动取流前先等清晰度就绪，避免 DASH 按 0 档提前选轨。
    final speedFuture = s._speedInitialized
        ? null
        : loadDefaultPlaybackSpeedSteps();
    if (!s._qualityInitialized) {
      final quality = await loadQuality();
      if (!active()) return;
      s._preferredQualityHeight = quality;
      s._qualityInitialized = true;
    }
    final fetchFuture = s.widget.service.fetchPlayback(
      s.widget.bvid,
      s.widget.cid,
      preferredHeight: s._preferredQualityHeight,
    );
    if (speedFuture != null) {
      final speed = await speedFuture;
      if (!active()) {
        fetchFuture.ignore();
        return;
      }
      s._setSpeedQuarterSteps(speed);
      s._speedInitialized = true;
    }
    final candidate = await fetchFuture;
    if (!active()) return;
    final budget = PlaybackAttemptBudget(timeoutMessage: '播放器初始化超时');
    final result = await loadPlayableController(
      candidate: candidate,
      budget: budget,
      isActive: active,
      failureLogOperation: '播放器初始化',
      afterInitialize: (c) => c.setVolume(s._volume),
      resumePosition: resumePosition,
      speedSteps: s._speedQuarterSteps,
      play: s._shouldPlay,
      onControllerAttached: (c) {
        s._controller = c;
        c.addListener(s._playerListener);
      },
      releaseController: (c) async {
        if (!s.mounted || !identical(s._controller, c)) return;
        s._controller = null;
        c.removeListener(s._playerListener);
        await disposePlaybackController(c, '释放播放器');
      },
      onPlayConfirmed: (_) =>
          s._pendingInitialSpeed = s._speedQuarterSteps != 4,
      onAttemptFailed: (elapsed) {
        if (kDebugMode) debugPrint('[timing] 播放器初始化失败: ${elapsed}ms');
      },
    );
    if (result == null) return;
    s._updateState(() => s._loading = false);
    if (kDebugMode) {
      debugPrint('[timing] 播放器初始化: ${budget.attemptElapsedMilliseconds}ms');
    }
    _applyPendingInitialSpeed(s);
  } catch (error) {
    final appError = AppError.from(error);
    appError.log('播放');
    if (active()) {
      s._updateState(() {
        s._loading = false;
        s._playbackError = appError;
      });
    }
  }
}

void _handlePlayerChanged(VideoPlayerViewState s) {
  _applyPendingInitialSpeed(s);
  final current = s._controller, value = current?.value;
  if (value != null && value.isInitialized && !value.hasError) {
    s._lastPlaybackPosition = value.position;
    final notifier = s.widget.positionNotifier;
    if (notifier != null && notifier.value != value.position) {
      notifier.value = value.position;
    }
    // 同一时间只保留一路视频声音：页面内开始播放时暂停小窗里的另一个视频。
    if (value.isPlaying &&
        miniPlayer.controller != null &&
        !identical(miniPlayer.controller, current)) {
      unawaited(miniPlayer.pause());
    }
  }
  if (!s._loading && !s._reportedRuntimeError && (value?.hasError ?? false)) {
    s._reportedRuntimeError = true;
    const AppError(AppErrorKind.playback).log('播放过程中发生错误');
  }
  if (!s._recordedPlayback && (value?.isPlaying ?? false)) {
    s._recordedPlayback = true;
    s.widget.onPlaybackStarted?.call();
  }
  _reportCompletionIfNeeded(s);
  if (!s.mounted) return;
  _syncMiniPlayerReady(s);
  final activeValue = s._controller?.value;
  if (activeValue != null &&
      !activeValue.hasError &&
      activeValue.size != s._lastVideoSize) {
    final size = s._lastVideoSize = activeValue.size;
    if (size.width.isFinite &&
        size.height.isFinite &&
        size.width > 0 &&
        size.height > 0) {
      _correctFullscreenOrientationForPortraitVideo(s);
      _syncPortraitVideoOrientationLock(s);
    }
  }
  final snapshot = (
    controller: s._controller,
    hasError: activeValue?.hasError ?? false,
    aspectRatio: s._effectiveAspectRatio,
  );
  if (snapshot == s._layoutSnapshot) return;
  s._layoutSnapshot = snapshot;
  s._refresh();
}

// 播放结束事件与进度轮询都会置 isCompleted，每段视频只上报一次。
void _reportCompletionIfNeeded(VideoPlayerViewState s) {
  final current = s._controller, v = current?.value;
  if (s._loading ||
      s._completionReported ||
      v == null ||
      !v.isInitialized ||
      v.hasError ||
      !v.isCompleted) {
    return;
  }
  s._completionReported = true;
  final generation = s._generation;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (s.mounted &&
        generation == s._generation &&
        identical(s._controller, current)) {
      s.widget.onPlaybackCompleted?.call();
    }
  });
}

void _applyPendingInitialSpeed(VideoPlayerViewState s) {
  final controller = s._controller;
  if (!s.mounted ||
      s._loading ||
      !s._pendingInitialSpeed ||
      controller == null ||
      !controller.value.isPlaying) {
    return;
  }
  s._pendingInitialSpeed = false;
  // iOS 的播放状态通知可能在 play() 期间使插件跳过首次倍速设置。
  controller.setPlaybackSpeed(s._speedQuarterSteps / 4).catchError((
    Object error,
  ) {
    AppError.from(error, playback: true).log('应用默认播放速度');
    if (s.mounted && identical(s._controller, controller)) {
      _showSnack(s, '应用默认播放速度失败，当前视频或设备可能不支持该倍速');
    }
  });
}
