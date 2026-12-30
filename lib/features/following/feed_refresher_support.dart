part of 'feed_refresher.dart';

// 风控节奏、节流预约与状态发布等辅助逻辑，并合并短时间内的快照写盘请求。
extension _FeedRefresherSupport on FeedRefresher {
  // 按作者 ID 生成稳定偏移，让每批到期时间自然散开；正常间隔 1000..1800ms，降速 3000..5000ms。
  int _authorOffsetMs(int id) => (id * 2654435761) % 30000;
  bool _isPausedAt(DateTime now) => _pausedUntil?.isAfter(now) ?? false;
  Duration _gap() => Duration(
    milliseconds:
        (_riskLevel > 0 ? 3000 : 1000) +
        _random.nextInt(_riskLevel > 0 ? 2001 : 801),
  );
  Duration _failureDelay(int failures) => _jittered(
    FeedRefresher._failureDelays[math.min(
      math.max(failures, 1) - 1,
      FeedRefresher._failureDelays.length - 1,
    )],
  );
  Duration _jittered(Duration base) {
    final spread = (base.inMilliseconds * 0.2).round();
    return Duration(
      milliseconds:
          base.inMilliseconds + _random.nextInt(spread * 2 + 1) - spread,
    );
  }

  // 冷却期内的连续风控不重复叠加冷却时长，冷却结束后再次触发才升级一级；任何风控触发都打断连续成功计数。
  void _noteRiskControl(DateTime now) {
    _successStreak = 0;
    if (_isPausedAt(now)) return;
    _riskLevel = math.min(_riskLevel + 1, FeedRefresher._riskPauses.length);
    _pausedUntil = now.add(
      _jittered(FeedRefresher._riskPauses[_riskLevel - 1]),
    );
  }

  // 连续成功达到阈值才将风控等级降一级，避免单次成功就清零导致再次快速撞上风控。
  void _noteSuccess() {
    if (++_successStreak < 10) return;
    _successStreak = 0;
    if (_riskLevel > 0 && --_riskLevel == 0) _pausedUntil = null;
  }

  bool _hasFailure(int id) => _failures.containsKey(id);
  void _failRetry(int id, DateTime now) => _retryAfter[id] = now.add(
    _failureDelay(_failures[id] = (_failures[id] ?? 0) + 1),
  );
  void _pruneRetries(bool Function(int) contains) {
    _failures.removeWhere((id, _) => !contains(id));
    _retryAfter.removeWhere((id, _) => !contains(id));
  }

  // 请求前按共享时间槽位预约节流，后台多并发时也串行错峰发包；手动按 400ms 错峰保留防风控节奏。
  Future<void> _pace() async {
    if (_disposed) return;
    final gap = _gap(),
        now = DateTime.now(),
        last = _lastStarted,
        wait = last == null ? Duration.zero : gap - now.difference(last);
    if (wait > Duration.zero) {
      _lastStarted = now.add(wait);
      await Future<void>.delayed(wait);
    } else {
      _lastStarted = now;
    }
  }

  Future<void> _takeTurn() async {
    final now = DateTime.now(),
        last = _manualLastStarted,
        wait = last == null
            ? Duration.zero
            : FeedRefresher._manualInterval - now.difference(last);
    if (wait > Duration.zero) {
      _manualLastStarted = now.add(wait);
      await Future<void>.delayed(wait);
    } else {
      _manualLastStarted = now;
    }
  }

  void _publish(
    Subscriptions store,
    FeedCache snapshot, {
    required bool loading,
    int completed = 0,
    int total = 0,
    bool storageFailed = false,
  }) {
    if (_disposed) return;
    final current = store.authors;
    state = FeedState(
      authors: current,
      videos: latestVideos(current, snapshot.videos),
      loading: loading,
      completed: completed,
      total: total,
      failed: storageFailed || current.any((a) => _hasFailure(a.id)),
    );
    _notify();
  }
}

// 合并短时间内的多次快照保存请求，避免每完成一个作者就整体写盘。
class _SnapshotSaver {
  _SnapshotSaver(this.onSave, this.onError);
  final Future<void> Function() onSave;
  final void Function(Object error) onError;
  Timer? _timer;
  Future<void>? _saving;
  bool _dirty = false, _disposed = false;
  void markDirty() {
    if (_disposed) return;
    _dirty = true;
    _timer ??= Timer(const Duration(seconds: 1), () {
      _timer = null;
      unawaited(_drain());
    });
  }

  Future<void> _drain() {
    if (_saving case final saving?) return saving;
    if (_disposed || !_dirty) return Future.value();
    return _saving = () async {
      try {
        while (!_disposed && _dirty) {
          _dirty = false;
          try {
            await onSave();
          } catch (error) {
            onError(error);
          }
        }
      } finally {
        _saving = null;
      }
    }();
  }

  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    while (!_disposed && (_dirty || _saving != null)) {
      await _drain();
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
  }
}
