import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

// media_kit 播放控制器适配层：用 libmpv 提供与 video_player 兼容的最小播放 API，支持独立音轨直连播放、真 0.5x–4.0x 变速不变调、动态画幅监听与缓冲状态跟踪。
class PlaybackValue {
  const PlaybackValue({
    required this.duration,
    this.size = Size.zero,
    this.position = Duration.zero,
    this.buffered = Duration.zero,
    this.isInitialized = false,
    this.isPlaying = false,
    this.isBuffering = false,
    this.isCompleted = false,
    this.playbackSpeed = 1.0,
    this.errorDescription,
  });
  const PlaybackValue.uninitialized() : this(duration: Duration.zero);
  final Duration duration, position, buffered;
  final Size size;
  final bool isInitialized, isPlaying, isBuffering, isCompleted;
  final double playbackSpeed;
  final String? errorDescription;
  bool get hasError => errorDescription != null;
  double get aspectRatio =>
      (!isInitialized || size.width == 0 || size.height == 0)
      ? 1.0
      : size.width / size.height;
  PlaybackValue copyWith({
    Duration? duration,
    Size? size,
    Duration? position,
    Duration? buffered,
    bool? isInitialized,
    bool? isPlaying,
    bool? isBuffering,
    bool? isCompleted,
    double? playbackSpeed,
    String? errorDescription,
  }) => PlaybackValue(
    duration: duration ?? this.duration,
    size: size ?? this.size,
    position: position ?? this.position,
    buffered: buffered ?? this.buffered,
    isInitialized: isInitialized ?? this.isInitialized,
    isPlaying: isPlaying ?? this.isPlaying,
    isBuffering: isBuffering ?? this.isBuffering,
    isCompleted: isCompleted ?? this.isCompleted,
    playbackSpeed: playbackSpeed ?? this.playbackSpeed,
    errorDescription: errorDescription ?? this.errorDescription,
  );
}

class MediaPlaybackController extends ChangeNotifier
    implements ValueListenable<PlaybackValue> {
  MediaPlaybackController.networkUrl(
    this.dataSource, {
    this.audioUri,
    this.httpHeaders = const {},
  });
  final Uri dataSource;
  final Uri? audioUri;
  final Map<String, String> httpHeaders;
  late final Player player;
  late final VideoController videoController;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  PlaybackValue _value = const PlaybackValue.uninitialized();
  Future<void>? _initializeFuture, _disposeFuture;
  Completer<void>? _readyCompleter;
  bool _playerCreated = false, _disposed = false;
  int _videoWidth = 0, _videoHeight = 0;
  Duration _bufferEnd = Duration.zero;
  @override
  PlaybackValue get value => _value;
  bool get _canControl => !_disposed && _playerCreated;
  Future<void> initialize() => _disposed
      ? Future.error(StateError('MediaPlaybackController 已释放'))
      : (_initializeFuture ??= _initialize());
  Future<void> _initialize() async {
    player = Player(
      configuration: const PlayerConfiguration(logLevel: MPVLogLevel.warn),
    );
    videoController = VideoController(player);
    _playerCreated = true;
    _attachStreamListeners();
    _syncFromState();
    await _configureMpv();
    if (_disposed) return;
    try {
      await player.open(
        Media(dataSource.toString(), httpHeaders: httpHeaders),
        play: false,
      );
    } catch (error) {
      if (_disposed) return;
      _setError(error.toString());
      throw StateError(_value.errorDescription ?? error.toString());
    }
    if (_disposed) return;
    await _waitForReady();
    if (_disposed) return;
    final error = _value.errorDescription;
    if (error != null) throw StateError(error);
    _setValue(_value.copyWith(isInitialized: true));
  }

  Future<void> _configureMpv() async {
    final dynamic platform = player.platform;
    if (platform is! NativePlayer) return;
    final audio = audioUri?.toString();
    if (audio != null) {
      // mpv 的 file-local 选项只能在 on_load 钩子内写入当前文件；audio-files 按 ':' 解析路径，需转义冒号。
      final escapedAudio = audio.replaceAll(':', r'\:');
      platform.onLoadHooks.add(() async {
        try {
          await platform.setProperty(
            'file-local-options/audio-files',
            escapedAudio,
          );
        } catch (_) {}
      });
    }
    Future<void> setProperty(String name, String value) async {
      try {
        await platform.setProperty(name, value);
      } catch (_) {}
    }

    try {
      await Future.wait<void>([
        setProperty('audio-pitch-correction', 'yes'),
        setProperty('demuxer-max-bytes', '${32 * 1024 * 1024}'),
        setProperty('demuxer-max-back-bytes', '${8 * 1024 * 1024}'),
      ]).timeout(const Duration(seconds: 5));
    } on TimeoutException {
      // 原生层初始化较慢时不阻塞打开流程，属性会在内部就绪后继续应用。
    }
  }

  void _attachStreamListeners() {
    void listen<T>(Stream<T> stream, void Function(T value) handler) =>
        _subscriptions.add(stream.listen(handler, onError: (Object _) {}));
    final s = player.stream;
    listen(
      s.playing,
      (v) => _setValue(
        _value.copyWith(
          isPlaying: v,
          isCompleted: v ? false : _value.isCompleted,
        ),
      ),
    );
    listen(s.position, (v) => _setValue(_value.copyWith(position: v)));
    listen(
      s.duration,
      (v) => _setValue(
        _value.copyWith(duration: v, buffered: _clampedBuffer(_bufferEnd, v)),
      ),
    );
    listen(s.buffer, (v) {
      _bufferEnd = v;
      _setValue(_value.copyWith(buffered: _clampedBuffer(v, _value.duration)));
    });
    listen(s.buffering, (v) => _setValue(_value.copyWith(isBuffering: v)));
    listen(s.completed, (v) => _setValue(_value.copyWith(isCompleted: v)));
    listen(s.rate, (v) => _setValue(_value.copyWith(playbackSpeed: v)));
    listen(s.error, _setError);
    listen(s.width, (v) => _setSize(v, _videoHeight));
    listen(s.height, (v) => _setSize(_videoWidth, v));
    listen(s.tracks, _handleTracks);
  }

  void _syncFromState() {
    final state = player.state;
    _videoWidth = state.width ?? 0;
    _videoHeight = state.height ?? 0;
    _bufferEnd = state.buffer;
    _setValue(
      _value.copyWith(
        duration: state.duration,
        position: state.position,
        buffered: _clampedBuffer(_bufferEnd, state.duration),
        size: Size(_videoWidth.toDouble(), _videoHeight.toDouble()),
        isPlaying: state.playing,
        isBuffering: state.buffering,
        isCompleted: state.completed,
        playbackSpeed: state.rate,
      ),
    );
  }

  void _setSize(int? w, int? h) {
    final width = w ?? 0, height = h ?? 0;
    if (width == _videoWidth && height == _videoHeight) return;
    _setValue(
      _value.copyWith(
        size: Size(
          (_videoWidth = width).toDouble(),
          (_videoHeight = height).toDouble(),
        ),
      ),
    );
  }

  void _handleTracks(Tracks tracks) {
    var next = _value;
    if (_videoWidth == 0 || _videoHeight == 0) {
      final selectedId = player.state.track.video.id;
      VideoTrack? candidate;
      for (final track in tracks.video) {
        if (track.id == 'auto' || track.id == 'no') continue;
        candidate ??= track;
        if (track.id == selectedId) {
          candidate = track;
          break;
        }
      }
      final width = candidate?.w ?? 0, height = candidate?.h ?? 0;
      if (width > 0 && height > 0) {
        _videoWidth = width;
        _videoHeight = height;
        next = next.copyWith(size: Size(width.toDouble(), height.toDouble()));
      }
    }
    _setValue(next);
  }

  Duration _clampedBuffer(Duration buffer, Duration duration) {
    if (buffer <= Duration.zero) return Duration.zero;
    return duration > Duration.zero && buffer > duration ? duration : buffer;
  }

  void _setError(String message) {
    final trimmed = message.trim();
    if (trimmed.isEmpty) return;
    if (kDebugMode) debugPrint('[playback] mpv error: $trimmed');
    _setValue(_value.copyWith(errorDescription: trimmed));
  }

  bool get _isReady =>
      _disposed ||
      _value.duration > Duration.zero ||
      _value.size.width > 0 ||
      _value.errorDescription != null;
  void _setValue(PlaybackValue next) {
    if (_disposed) return;
    _value = next;
    final completer = _readyCompleter;
    if (_isReady && completer != null && !completer.isCompleted) {
      completer.complete();
    }
    notifyListeners();
  }

  Future<void> _waitForReady() async {
    if (_isReady) return;
    final completer = _readyCompleter ??= Completer<void>();
    final timer = Timer(const Duration(seconds: 15), () {
      if (!completer.isCompleted) completer.complete();
    });
    try {
      await completer.future;
    } finally {
      timer.cancel();
    }
  }

  Future<void> _act(
    Future<void> Function() action, [
    PlaybackValue Function()? update,
  ]) async {
    if (!_canControl) return;
    await action();
    if (update != null) _setValue(update());
  }

  Future<void> play() => _act(
    () => player.play(),
    () => _value.copyWith(isPlaying: true, isCompleted: false),
  );
  Future<void> pause() =>
      _act(() => player.pause(), () => _value.copyWith(isPlaying: false));
  Future<void> setPlaybackSpeed(double speed) => _act(
    () => player.setRate(speed),
    () => _value.copyWith(playbackSpeed: speed),
  );
  Future<void> setVolume(double volume) =>
      _act(() => player.setVolume(volume.clamp(0.0, 1.0).toDouble() * 100.0));
  Future<void> seekTo(Duration position) async {
    if (!_canControl) return;
    final duration = _value.duration;
    var target = position < Duration.zero ? Duration.zero : position;
    if (duration > Duration.zero && target > duration) target = duration;
    await player.seek(target);
    _setValue(
      _value.copyWith(
        position: target,
        isCompleted: duration > Duration.zero && target < duration
            ? false
            : _value.isCompleted,
      ),
    );
  }

  Future<void> _releaseResources() async {
    final subscriptions = List<StreamSubscription<dynamic>>.of(_subscriptions);
    _subscriptions.clear();
    for (final subscription in subscriptions) {
      try {
        await subscription.cancel();
      } catch (_) {}
    }
    if (!_playerCreated) return;
    try {
      await player.dispose();
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    final existing = _disposeFuture;
    if (existing != null) {
      await existing;
      return;
    }
    _disposed = true;
    final ready = _readyCompleter;
    if (ready != null && !ready.isCompleted) ready.complete();
    final releasing = _disposeFuture = _releaseResources();
    try {
      await releasing;
    } finally {
      super.dispose();
    }
  }
}

class PlaybackVideoView extends StatelessWidget {
  const PlaybackVideoView(
    this.controller, {
    super.key,
    this.fit = BoxFit.contain,
    this.controls = NoVideoControls,
  });
  final MediaPlaybackController controller;
  final BoxFit fit;
  final VideoControlsBuilder? controls;
  @override
  Widget build(BuildContext context) => Video(
    controller: controller.videoController,
    controls: controls,
    fit: fit,
    fill: Colors.transparent,
  );
}
