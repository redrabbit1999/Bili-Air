part of 'video_player_view.dart';

// 播放器全屏与交互策略：管理 Overlay 全屏/原生全屏、App 内小窗与系统画中画交接、iOS 竖版与横屏方向锁定纠偏、下拉进入小窗手势及桌面端快捷键。

void _openMiniPlayer(VideoPlayerViewState s, {bool animateFromPlayer = false}) {
  final controller = s._controller;
  if (controller == null ||
      s._loading ||
      s._playbackError != null ||
      controller.value.hasError) {
    return;
  }
  final box = s.context.findRenderObject();
  final sourceRect = animateFromPlayer && box is RenderBox && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
  if (s._fullscreenOverlay != null) _toggleFullscreen(s);
  s._generation++;
  controller.removeListener(s._playerListener);
  s._controller = null;
  miniPlayer.open(
    s.widget.bvid,
    s.widget.cid,
    controller,
    sourceRect: sourceRect,
    playback: s.widget.miniPlayerPlayback,
  );
  s._resetPlayerTransient(loading: true);
  s.widget.onClose?.call();
}

void _setNativeFullscreen(bool fullscreen) {
  if (defaultTargetPlatform != TargetPlatform.macOS) return;
  VideoPlayerViewState._fullscreenChannel
      .invokeMethod<void>('setFullscreen', fullscreen)
      .catchError((Object error) => AppError.from(error).log('切换全屏'));
}

void _setOrientations(
  VideoPlayerViewState s,
  List<DeviceOrientation> orientations,
) {
  s._orientationQueue = s._orientationQueue.then(
    (_) => ScreenOrientation.setPlayerOrientations(orientations),
  );
}

void _releaseOrientationLocks(VideoPlayerViewState s) {
  if (!s._portraitVideoLocked &&
      !s._landscapeOrientationLocked &&
      !s._portraitFullscreenLocked) {
    return;
  }
  s._portraitVideoLocked = false;
  s._landscapeOrientationLocked = false;
  s._portraitFullscreenLocked = false;
  _setOrientations(s, []);
}

void _clearReturningToPortrait(VideoPlayerViewState s) {
  if (!s._returningToPortrait) return;
  s._returningToPortrait = false;
  _setOrientations(s, []);
}

// iOS 移动端竖版视频始终锁定竖屏，横握也不随系统旋转；切换为横版视频时在未处于其他方向锁定时释放。
void _syncPortraitVideoOrientationLock(VideoPlayerViewState s) {
  if (!s._usesSystemPictureInPicture) return;
  if (s._isPortraitVideo) {
    if (s._portraitVideoLocked) return;
    s._portraitVideoLocked = true;
    _setOrientations(s, [DeviceOrientation.portraitUp]);
    return;
  }
  if (!s._portraitVideoLocked) return;
  s._portraitVideoLocked = false;
  if (!s._landscapeOrientationLocked &&
      !s._portraitFullscreenLocked &&
      !s._returningToPortrait) {
    _setOrientations(s, []);
  }
}

void _handleOrientationChange(VideoPlayerViewState s, Orientation orientation) {
  final previous = s._lastOrientation;
  s._lastOrientation = orientation;
  if (orientation == Orientation.portrait) _clearReturningToPortrait(s);
  if (orientation == previous) return;
  if (orientation == Orientation.landscape) {
    if (s.widget.autoFullscreenInLandscape &&
        !s._isPortraitVideo &&
        s._fullscreenOverlay == null &&
        (ModalRoute.of(s.context)?.isCurrent ?? true)) {
      _enterFullscreen(s);
    }
  } else if (s._fullscreenOverlay != null &&
      !s._landscapeOrientationLocked &&
      !s._portraitFullscreenLocked) {
    _exitFullscreen(s);
  }
}

void _toggleFullscreen(VideoPlayerViewState s) {
  if (s._fullscreenOverlay != null) {
    _exitFullscreen(s, returnToPortrait: true);
    return;
  }
  _enterFullscreen(s);
  if (!s._usesSystemPictureInPicture) return;
  if (s._isPortraitVideo) {
    // 竖版视频在 iOS 上无论竖握还是横握都进入竖屏全屏，避免横屏画面过小。
    s._portraitFullscreenLocked = true;
    _setOrientations(s, [DeviceOrientation.portraitUp]);
    return;
  }
  if (MediaQuery.orientationOf(s.context) == Orientation.portrait) {
    // 保持横屏直到退出，避免手机竖持时系统立即旋转回去。
    s._landscapeOrientationLocked = true;
    _setOrientations(s, [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }
  // 首帧即点全屏时实际尺寸可能未到达，待 value.size 更新后自动纠偏为竖屏全屏。
}

// media_kit 实时尺寸到达后，若全屏中的视频实为竖版，则释放横屏锁定并纠正为竖屏全屏。
void _correctFullscreenOrientationForPortraitVideo(VideoPlayerViewState s) {
  if (!s._usesSystemPictureInPicture ||
      s._fullscreenOverlay == null ||
      s._portraitFullscreenLocked ||
      s._returningToPortrait ||
      !s._isPortraitVideo) {
    return;
  }
  _releaseOrientationLocks(s);
  s._portraitFullscreenLocked = true;
  _setOrientations(s, [DeviceOrientation.portraitUp]);
}

void _exitFullscreen(VideoPlayerViewState s, {bool returnToPortrait = false}) {
  final portraitLocked = s._portraitFullscreenLocked;
  s._landscapeOrientationLocked = false;
  s._portraitFullscreenLocked = false;
  if (s._usesSystemPictureInPicture && s._isPortraitVideo) {
    // 退出全屏后仍是竖版视频，保持竖屏锁定，避免回到竖屏瞬间被横握手势解锁。
    s._portraitVideoLocked = true;
    _setOrientations(s, [DeviceOrientation.portraitUp]);
  } else if (returnToPortrait &&
      !portraitLocked &&
      s.widget.autoFullscreenInLandscape &&
      s._usesSystemPictureInPicture &&
      MediaQuery.orientationOf(s.context) == Orientation.landscape) {
    s._portraitVideoLocked = false;
    s._returningToPortrait = true;
    _setOrientations(s, [DeviceOrientation.portraitUp]);
  } else {
    s._portraitVideoLocked = false;
    _setOrientations(s, []);
  }
  _tearDownFullscreen(s);
  s._refresh();
}

void _enterFullscreen(VideoPlayerViewState s) {
  _clearReturningToPortrait(s);
  s._fullscreenOverlay = OverlayEntry(
    builder: (context) => Material(
      color: AppColors.black,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () =>
              _toggleFullscreen(s),
        },
        // 统一由外层 SafeArea 实时驱动全屏安全区，规避 media_kit_video 的 Theme.updateShouldNotify 反向判断。
        child: FocusScope(
          node: s._fullscreenFocus,
          autofocus: true,
          child: SafeArea(child: _buildPlayer(s, fullscreen: true)),
        ),
      ),
    ),
  );
  Overlay.of(s.context, rootOverlay: true).insert(s._fullscreenOverlay!);
  if (s._usesNativeFullscreen) {
    VideoPlayerViewState._fullscreenChannel.setMethodCallHandler((call) async {
      if (call.method == 'exited' &&
          s.mounted &&
          s._fullscreenOverlay != null) {
        _toggleFullscreen(s);
      }
    });
    _setNativeFullscreen(true);
  }
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (s.mounted && s._fullscreenOverlay != null) {
      s._fullscreenFocus.requestFocus();
    }
  });
  s._refresh();
}

void _tearDownFullscreen(VideoPlayerViewState s) {
  if (s._fullscreenOverlay != null && s._usesNativeFullscreen) {
    VideoPlayerViewState._fullscreenChannel.setMethodCallHandler(null);
    _setNativeFullscreen(false);
  }
  s._fullscreenOverlay?.remove();
  s._fullscreenOverlay?.dispose();
  s._fullscreenOverlay = null;
}

bool _canHandleShortcut(VideoPlayerViewState s) =>
    s.mounted &&
    !s._loading &&
    s._playbackError == null &&
    s._controller != null &&
    !s._controller!.value.hasError &&
    (ModalRoute.of(s.context)?.isCurrent ?? true);
void _setPlaying(VideoPlayerViewState s, bool playing) {
  if (!_canHandleShortcut(s)) return;
  final controller = s._controller!;
  s._shouldPlay = playing;
  unawaited(
    _guardPlayback(
      playing ? controller.play : controller.pause,
      playing ? '播放' : '暂停',
    ),
  );
}

void _togglePlayOrPause(VideoPlayerViewState s) {
  if (_canHandleShortcut(s)) _setPlaying(s, !s._controller!.value.isPlaying);
}

void _seekBy(VideoPlayerViewState s, int seconds) {
  if (!_canHandleShortcut(s)) return;
  final controller = s._controller!;
  final target = controller.value.position + Duration(seconds: seconds);
  unawaited(
    _guardPlayback(() => controller.seekTo(target), seconds < 0 ? '快退' : '快进'),
  );
}

Map<ShortcutActivator, VoidCallback> _buildDesktopShortcuts(
  VideoPlayerViewState s,
) => {
  const SingleActivator(LogicalKeyboardKey.space): () => _togglePlayOrPause(s),
  const SingleActivator(LogicalKeyboardKey.mediaPlayPause): () =>
      _togglePlayOrPause(s),
  const SingleActivator(LogicalKeyboardKey.mediaPlay): () =>
      _setPlaying(s, true),
  const SingleActivator(LogicalKeyboardKey.mediaPause): () =>
      _setPlaying(s, false),
  const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
      _seekBy(s, -(PlaybackSettings.cachedSeekSeconds ?? s._seekSeconds)),
  const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
      _seekBy(s, PlaybackSettings.cachedSeekSeconds ?? s._seekSeconds),
  const SingleActivator(LogicalKeyboardKey.arrowUp): () {
    if (_canHandleShortcut(s)) {
      _setVolume(s, s._volume + VideoPlayerViewState._volumeShortcutStep);
    }
  },
  const SingleActivator(LogicalKeyboardKey.arrowDown): () {
    if (_canHandleShortcut(s)) {
      _setVolume(s, s._volume - VideoPlayerViewState._volumeShortcutStep);
    }
  },
};

// 页面位于滚动容器顶部时，按下并竖直下拉超过阈值即收成小窗，水平拖动或已滚动时让给原手势。
void _beginMiniPlayerDrag(
  VideoPlayerViewState s,
  PointerDownEvent event,
  BuildContext context,
) {
  if (s._miniDragPointer != null) {
    _endMiniPlayerDrag(s, s._miniDragPointer!);
    return;
  }
  if (!s._usesMiniPlayer ||
      s.widget.onClose == null ||
      s._fullscreenOverlay != null) {
    return;
  }
  final position = Scrollable.maybeOf(context)?.position;
  if (position != null && position.pixels > position.minScrollExtent + 0.5) {
    return;
  }
  s._miniDragPointer = event.pointer;
  s._miniDragStart = event.position;
  s._miniDragGeneration = s._generation;
}

void _updateMiniPlayerDrag(VideoPlayerViewState s, PointerMoveEvent event) {
  final start = s._miniDragStart;
  if (event.pointer != s._miniDragPointer || start == null) return;
  if (s._miniDragGeneration != s._generation) {
    _endMiniPlayerDrag(s, event.pointer);
    return;
  }
  final delta = event.position - start;
  if (delta.dx.abs() > 20 && delta.dx.abs() > delta.dy.abs()) {
    _endMiniPlayerDrag(s, event.pointer);
    return;
  }
  if (delta.dy >= 80 && delta.dy > delta.dx.abs() * 1.5) {
    _endMiniPlayerDrag(s, event.pointer);
    _openMiniPlayer(s, animateFromPlayer: true);
  }
}

void _endMiniPlayerDrag(VideoPlayerViewState s, int pointer) {
  if (pointer != s._miniDragPointer) return;
  s._miniDragPointer = null;
  s._miniDragStart = null;
  s._miniDragGeneration = null;
}
