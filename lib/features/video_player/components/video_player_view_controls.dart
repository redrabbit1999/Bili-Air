part of 'video_player_view.dart';

// 播放器控制栏与音量/倍速交互：按宽/窄屏切换桌面与移动控制栏主题，渲染顶部返回/小窗按钮、底部进度条与倍速/静音/全屏入口，并处理音量、静音和倍速修改。

// 音量、静音、倍速选择与下拉进入应用内小窗手势。
void _setVolume(VideoPlayerViewState s, double value) {
  final v = value.clamp(0.0, 1.0);
  if (v == s._volume) return;
  s._updateState(() {
    s._volume = v;
    s._volumeNotifier.value = v;
    if (v > 0) s._lastAudibleVolume = v;
  });
  s._fullscreenOverlay?.markNeedsBuild();
  final controller = s._controller;
  if (controller != null) {
    unawaited(_guardPlayback(() => controller.setVolume(v), '调整音量'));
  }
}

void _toggleMute(VideoPlayerViewState s) {
  final mute = s._volume > 0;
  if (mute) s._lastAudibleVolume = s._volume;
  _setVolume(
    s,
    mute ? 0.0 : (s._lastAudibleVolume > 0 ? s._lastAudibleVolume : 1.0),
  );
}

Future<void> _selectSpeedSteps(VideoPlayerViewState s, int steps) async {
  final target = clampPlaybackSpeed(steps);
  if (target == s._speedQuarterSteps) return;
  await _changeSpeed(s, target - s._speedQuarterSteps);
  if (s._speedQuarterSteps != target) return;
  try {
    await PlaybackSettings().saveSpeedSteps(target);
  } catch (error) {
    AppError.from(error).log('保存播放速度');
  }
}

Future<void> _changeSpeed(VideoPlayerViewState s, int delta) async {
  final controller = s._controller;
  final newSteps = clampPlaybackSpeed(s._speedQuarterSteps + delta);
  if (controller == null ||
      s._changingSpeed ||
      newSteps == s._speedQuarterSteps) {
    return;
  }
  final previousSpeed = s._speedQuarterSteps / 4;
  s._changingSpeed = true;
  try {
    await controller.setPlaybackSpeed(newSteps / 4);
    if (_isCurrent(s, controller)) {
      s._updateState(() => s._setSpeedQuarterSteps(newSteps));
    }
  } catch (error) {
    AppError.from(error, playback: true).log('调整播放速度');
    try {
      await controller.setPlaybackSpeed(previousSpeed);
    } catch (restoreError) {
      AppError.from(restoreError, playback: true).log('恢复播放速度');
    }
    if (_isCurrent(s, controller)) _showSnack(s, '调整播放速度失败，当前视频或设备可能不支持该倍速');
  } finally {
    s._changingSpeed = false;
  }
}

Widget _buildPlayer(VideoPlayerViewState s, {bool fullscreen = false}) {
  final controller = s._controller;
  final ready =
      !s._loading &&
      s._playbackError == null &&
      controller != null &&
      !controller.value.hasError;
  final controlsInTitleBar = s.widget.titleBarControls && !fullscreen;
  final Widget body;
  if (s._loading) {
    body = const Center(child: CircularProgressIndicator());
  } else if (s._deferredForMiniPlayer) {
    body = Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            '小窗播放中',
            style: TextStyle(color: AppColors.white, fontSize: 14),
          ),
          TextButton.icon(
            key: const ValueKey('video-player-resume-from-mini'),
            onPressed: () => _resumeFromMiniPlayerDeferral(s),
            icon: const Icon(Icons.play_arrow_rounded, color: AppColors.white),
            label: const Text('播放本页', style: TextStyle(color: AppColors.white)),
          ),
        ],
      ),
    );
  } else if (s._playbackError != null ||
      controller == null ||
      controller.value.hasError) {
    final failure = s._playbackError ?? const AppError(AppErrorKind.playback);
    body = ErrorMessage(
      message: failure.message('视频播放失败，可能需要登录或暂不可用'),
      onRetry: () => _load(s),
    );
  } else {
    body = SizedBox.expand(
      child: _buildThemedVideo(
        s,
        controller,
        fullscreen: fullscreen,
        ready: ready,
        controlsInTitleBar: controlsInTitleBar,
      ),
    );
  }
  // 加载中或失败时控件栏尚未挂载，保留左上角返回兜底入口。
  final content = !ready && s.widget.onClose != null && !controlsInTitleBar
      ? Stack(
          alignment: Alignment.center,
          children: [
            body,
            Positioned(
              left: 4,
              top: 4,
              child: _backButton(
                s,
                fullscreen,
                key: const ValueKey('video-player-back-fallback'),
              ),
            ),
          ],
        )
      : body;
  return ColoredBox(color: AppColors.black, child: content);
}

// 控制栏主题：按宽/窄屏布局（fillAvailable）切换桌面端/移动端控制栏样式，底部按宽度分级隐藏次要控件。
Widget _buildThemedVideo(
  VideoPlayerViewState s,
  MediaPlaybackController controller, {
  required bool fullscreen,
  required bool ready,
  required bool controlsInTitleBar,
}) {
  final topBar = _topButtonBar(
    s,
    fullscreen: fullscreen,
    ready: ready,
    controlsInTitleBar: controlsInTitleBar,
  );
  final speedButton = _speedButton(s),
      fullscreenButton = _fullscreenButton(s, fullscreen);
  // 窄屏（!fillAvailable，含电脑窄屏窗口）与手机端共用移动端控制栏，宽屏分栏（fillAvailable）使用桌面端控制栏。
  // LayoutBuilder 收进 bottomButtonBar 内，绕开 media_kit_video 的 Theme.updateShouldNotify 反向判断。
  final mobileTheme = MaterialVideoControlsThemeData(
    seekGesture: true,
    seekOnDoubleTap: true,
    onVolumeChanged: (v) => _setVolume(s, v),
    initialVolume: s._volume,
    padding: EdgeInsets.zero,
    seekOnDoubleTapBackwardDuration: Duration(seconds: s._seekSeconds),
    seekOnDoubleTapForwardDuration: Duration(seconds: s._seekSeconds),
    automaticallyImplySkipNextButton: false,
    automaticallyImplySkipPreviousButton: false,
    backdropColor: Colors.black.withValues(alpha: 0.25),
    buttonBarHeight: 68.0,
    displaySeekBar: false,
    primaryButtonBar: const [],
    topButtonBar: topBar,
    topButtonBarMargin: const EdgeInsets.symmetric(horizontal: 8.0),
    bottomButtonBar: [
      Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            LayoutBuilder(
              builder: (_, c) => Row(
                children: [
                  const MaterialPlayOrPauseButton(iconSize: 24.0),
                  if (c.maxWidth >= 220) _muteButton(s),
                  if (c.maxWidth >= 140)
                    const MaterialPositionIndicator(style: _playerTimeStyle),
                  const Spacer(),
                  if (c.maxWidth >= 180) speedButton,
                  fullscreenButton,
                ],
              ),
            ),
            RoundedVideoSeekBar(controller: controller),
          ],
        ),
      ),
    ],
    bottomButtonBarMargin: const EdgeInsets.only(
      left: 12.0,
      right: 12.0,
      bottom: 12.0,
    ),
  );
  final desktopTheme = MaterialDesktopVideoControlsThemeData(
    automaticallyImplySkipNextButton: false,
    automaticallyImplySkipPreviousButton: false,
    // 自定义全屏仍由页面内 OverlayEntry 承载，禁用 media_kit 自带全屏路由；快捷键改为项目状态联动映射，避免触发自带全屏并保持 _volume/_seekSeconds/_shouldPlay 同步。
    toggleFullscreenOnDoublePress: false,
    padding: EdgeInsets.zero,
    keyboardShortcuts: _buildDesktopShortcuts(s),
    buttonBarHeight: 68.0,
    buttonBarButtonSize: 24.0,
    displaySeekBar: false,
    volumeBarColor: AppColors.playerSliderInactive,
    volumeBarActiveColor: AppColors.playerSliderActive,
    topButtonBar: topBar,
    topButtonBarMargin: const EdgeInsets.symmetric(horizontal: 8.0),
    bottomButtonBar: [
      Expanded(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RoundedVideoSeekBar(controller: controller, desktop: true),
            LayoutBuilder(
              builder: (_, c) => Row(
                children: [
                  const MaterialDesktopPlayOrPauseButton(),
                  if (c.maxWidth >= 320) const MaterialDesktopVolumeButton(),
                  if (c.maxWidth >= 190)
                    const MaterialDesktopPositionIndicator(
                      style: _playerTimeStyle,
                    ),
                  const Spacer(),
                  if (c.maxWidth >= 240) speedButton,
                  fullscreenButton,
                ],
              ),
            ),
          ],
        ),
      ),
    ],
    bottomButtonBarMargin: const EdgeInsets.symmetric(horizontal: 12.0),
  );
  final video = PlaybackVideoView(
    controller,
    controls: s.widget.fillAvailable
        ? MaterialDesktopVideoControls
        : MaterialVideoControls,
  );
  return MaterialVideoControlsTheme(
    normal: mobileTheme,
    fullscreen: mobileTheme,
    child: MaterialDesktopVideoControlsTheme(
      normal: desktopTheme,
      fullscreen: desktopTheme,
      child: Builder(
        builder: (context) => Listener(
          onPointerDown: (event) => _beginMiniPlayerDrag(s, event, context),
          onPointerMove: (event) => _updateMiniPlayerDrag(s, event),
          onPointerUp: (e) => _endMiniPlayerDrag(s, e.pointer),
          onPointerCancel: (e) => _endMiniPlayerDrag(s, e.pointer),
          child: video,
        ),
      ),
    ),
  );
}

List<Widget> _topButtonBar(
  VideoPlayerViewState s, {
  required bool fullscreen,
  required bool ready,
  required bool controlsInTitleBar,
}) {
  final hasBack = s.widget.onClose != null && !controlsInTitleBar;
  final showMini =
      ready &&
      !controlsInTitleBar &&
      s._usesMiniPlayer &&
      s.widget.onClose != null;
  if (!hasBack && !showMini) return const [];
  return [
    if (hasBack) _backButton(s, fullscreen),
    const Spacer(),
    if (showMini)
      _iconButton(
        Icons.flip_to_front,
        '应用内小窗播放',
        () => _openMiniPlayer(s, animateFromPlayer: true),
        key: const ValueKey('video-player-in-app-mini'),
      ),
  ];
}

Widget _backButton(VideoPlayerViewState s, bool fullscreen, {Key? key}) =>
    _iconButton(Icons.arrow_back, '返回', () {
      if (fullscreen) _toggleFullscreen(s);
      s.widget.onClose!();
    }, key: key);
Widget _fullscreenButton(VideoPlayerViewState s, bool fullscreen) =>
    _iconButton(
      fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
      fullscreen ? '退出全屏' : '全屏',
      () => _toggleFullscreen(s),
    );

// 宽/窄屏共用的倍速快捷入口：显示倍速图标，点击后在按钮上方弹出倍速面板。
Widget _speedButton(VideoPlayerViewState s) => Builder(
  builder: (anchorContext) => _iconButton(
    Icons.speed_outlined,
    '播放速度',
    () => showVideoPlayerSettingsMenu(
      anchorContext: anchorContext,
      builder: (menuContext, dismissMenu) => ValueListenableBuilder<int>(
        valueListenable: s._speedStepsNotifier,
        builder: (context, currentSteps, _) => VideoPlayerSpeedMenu(
          speedQuarterSteps: currentSteps,
          changingSpeed: s._changingSpeed,
          onSelectSpeed: (value) {
            dismissMenu();
            _selectSpeedSteps(s, value);
          },
          speedChoices: _presetSpeedSteps,
        ),
      ),
    ),
    key: const ValueKey('video-player-speed'),
  ),
);

Widget _muteButton(VideoPlayerViewState s) => ValueListenableBuilder<double>(
  valueListenable: s._volumeNotifier,
  builder: (context, volume, _) => _iconButton(
    volume <= 0
        ? Icons.volume_off_rounded
        : volume < 0.5
        ? Icons.volume_down_rounded
        : Icons.volume_up_rounded,
    volume <= 0 ? '取消静音' : '静音',
    () => _toggleMute(s),
  ),
);

Widget _iconButton(
  IconData icon,
  String tooltip,
  VoidCallback? onPressed, {
  Key? key,
  Widget? iconWidget,
}) => IconButton(
  key: key,
  tooltip: tooltip,
  onPressed: onPressed,
  icon: iconWidget ?? Icon(icon),
  iconSize: 22,
  color: AppColors.white,
  disabledColor: AppColors.playerDisabled,
  padding: EdgeInsets.zero,
  constraints: const BoxConstraints.tightFor(width: 40, height: 40),
  style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
);
