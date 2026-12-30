import 'dart:async';

import '../../../errors/app_error.dart';
import '../../settings/playback_settings.dart';
import 'media_playback_controller.dart';
import 'video_service.dart';

// 播放工具：由单个播放候选直接创建播放器控制器，提供单候选加载流程、播放超时预算、默认倍速读取与宽高清晰度档位换算。
MediaPlaybackController createPlaybackController(PlaybackCandidate candidate) =>
    MediaPlaybackController.networkUrl(
      candidate.uri,
      audioUri: candidate.audioUri,
      httpHeaders: candidate.headers,
    );
int qualityTierForSize(double width, double height) {
  if (width > 0 && height > 0) {
    final shortSide = width < height ? width : height,
        longSide = width > height ? width : height;
    if (longSide >= 7600 || shortSide >= 4200) return 4320;
    if (longSide >= 3800 || shortSide >= 2100) return 2160;
    if (longSide >= 1900 || shortSide >= 1000) return 1080;
    if (longSide >= 1200 || shortSide >= 700) return 720;
    if (longSide >= 800 || shortSide >= 450) return 480;
    return shortSide >= 300 ? 360 : 0;
  }
  if (width >= 7600 || height >= 4200) return 4320;
  if (width >= 3800 || height >= 2100) return 2160;
  if (width >= 1900 || height >= 1000) return 1080;
  if (width >= 1200 || height >= 700) return 720;
  if (width >= 600 || height >= 400) return 480;
  return height >= 300 ? 360 : 0;
}

Future<int> loadDefaultPlaybackSpeedSteps() async {
  try {
    return await PlaybackSettings().loadSpeedSteps();
  } catch (error) {
    AppError.from(error).log('读取默认播放速度');
    return 4;
  }
}

Future<void> disposePlaybackController(
  MediaPlaybackController controller,
  String logOperation,
) async {
  try {
    await controller.dispose();
  } catch (error) {
    AppError.from(error, playback: true).log(logOperation);
  }
}

class PlaybackAttemptBudget {
  PlaybackAttemptBudget({
    this.attemptLimit = const Duration(seconds: 12),
    this.totalLimit = const Duration(seconds: 45),
    required this.timeoutMessage,
    String? totalTimeoutMessage,
  }) : totalTimeoutMessage = totalTimeoutMessage ?? timeoutMessage;
  final Duration attemptLimit, totalLimit;
  final String timeoutMessage, totalTimeoutMessage;
  final Stopwatch _total = Stopwatch()..start(), _attempt = Stopwatch();
  int get attemptElapsedMilliseconds => _attempt.elapsedMilliseconds;
  void beginAttempt() => _attempt
    ..reset()
    ..start();
  void ensureTotal() {
    if (_total.elapsed >= totalLimit) {
      throw TimeoutException(totalTimeoutMessage);
    }
  }

  Duration remaining() {
    final totalLeft = totalLimit - _total.elapsed;
    if (totalLeft <= Duration.zero) throw TimeoutException(totalTimeoutMessage);
    final attemptLeft = attemptLimit - _attempt.elapsed;
    if (attemptLeft <= Duration.zero) throw TimeoutException(timeoutMessage);
    return attemptLeft < totalLeft ? attemptLeft : totalLeft;
  }
}

Future<MediaPlaybackController?> loadPlayableController({
  required PlaybackCandidate candidate,
  required PlaybackAttemptBudget budget,
  required bool Function() isActive,
  required String failureLogOperation,
  Future<void> Function(MediaPlaybackController controller)? releaseController,
  Duration? resumePosition,
  int speedSteps = 4,
  bool play = true,
  bool tolerateSpeedFailure = false,
  String speedFailureLogOperation = '应用默认播放速度',
  Future<void> Function(MediaPlaybackController controller)? afterInitialize,
  void Function(MediaPlaybackController controller)? onControllerAttached,
  void Function(MediaPlaybackController controller)? onPlayConfirmed,
  void Function(int elapsedMilliseconds)? onAttemptFailed,
}) async {
  if (!isActive()) return null;
  budget.ensureTotal();
  budget.beginAttempt();
  MediaPlaybackController? controller;
  Future<void> release() async {
    final current = controller;
    controller = null;
    if (current == null) return;
    if (releaseController != null) {
      await releaseController(current);
    } else {
      await disposePlaybackController(current, '释放播放器');
    }
  }

  try {
    final created = createPlaybackController(candidate);
    controller = created;
    onControllerAttached?.call(created);
    await created.initialize().timeout(budget.remaining());
    if (!isActive()) return await _cancelled(release);
    if (afterInitialize != null) {
      await afterInitialize(created).timeout(budget.remaining());
      if (!isActive()) return await _cancelled(release);
    }
    if (resumePosition != null && resumePosition > Duration.zero) {
      final duration = created.value.duration;
      final target = resumePosition > duration ? duration : resumePosition;
      if (target > Duration.zero) {
        await created.seekTo(target).timeout(budget.remaining());
      }
    }
    Future<void> setSpeed() =>
        created.setPlaybackSpeed(speedSteps / 4).timeout(budget.remaining());
    if (speedSteps != 4 && !tolerateSpeedFailure) await setSpeed();
    if (!isActive()) return await _cancelled(release);
    if (play) {
      await created.play().timeout(budget.remaining());
      if (!isActive()) return await _cancelled(release);
      onPlayConfirmed?.call(created);
    }
    if (speedSteps != 4 && tolerateSpeedFailure) {
      try {
        await setSpeed();
      } catch (error) {
        AppError.from(error, playback: true).log(speedFailureLogOperation);
      }
    }
    if (!isActive()) return await _cancelled(release);
    controller = null;
    return created;
  } catch (error, stack) {
    onAttemptFailed?.call(budget.attemptElapsedMilliseconds);
    AppError.from(error, playback: true).log(failureLogOperation);
    await release();
    if (!isActive()) return null;
    Error.throwWithStackTrace(error, stack);
  }
}

Future<MediaPlaybackController?> _cancelled(
  Future<void> Function() release,
) async {
  await release();
  return null;
}
