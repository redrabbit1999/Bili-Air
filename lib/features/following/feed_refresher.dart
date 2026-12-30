import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../errors/app_error.dart';
import '../../shared/author.dart';
import '../../shared/popular_video.dart';
import '../author/services/author_service.dart';
import 'feed_refresh_policy.dart';
import 'subscriptions.dart';

part 'feed_refresher_runner.dart';
part 'feed_refresher_support.dart';

// 维护订阅动态状态，内聚后台错峰刷新周期、手动全量刷新、生命周期调度与缓存发布。
final feedRefresher = FeedRefresher();

enum _Result { skip, ok, fail, risk }

class FeedState {
  const FeedState({
    this.authors = const [],
    this.videos = const [],
    this.loading = false,
    this.completed = 0,
    this.total = 0,
    this.failed = false,
  });
  final List<Author> authors;
  final List<PopularVideo> videos;
  final bool loading, failed;
  final int completed, total;
}

class FeedRefresher extends ChangeNotifier with WidgetsBindingObserver {
  static const _checkPeriod = Duration(minutes: 5),
      _metadataPeriod = Duration(hours: 24);
  static const _maxBatch = 15,
      _maxConcurrency = 4,
      _backgroundConcurrency = 2,
      _manualInterval = Duration(milliseconds: 400);
  static const _failureDelays = [
    Duration(seconds: 5),
    Duration(seconds: 15),
    Duration(seconds: 30),
    Duration(minutes: 1),
    Duration(minutes: 2),
    Duration(minutes: 3),
  ];
  // 风控冷却梯度逐级拉长，触发间隔足够久才放行，避免连续试探加剧风控。
  static const _riskPauses = [
    Duration(minutes: 1),
    Duration(minutes: 3),
    Duration(minutes: 10),
    Duration(minutes: 30),
  ];
  final _random = math.Random();
  final _failures = <int, int>{},
      _retryAfter = <int, DateTime>{},
      _newVideoIds = <String>{};
  Subscriptions? _store;
  AuthorService? _service;
  Timer? _timer;
  int _version = 0,
      _total = 0,
      _completed = 0,
      _riskLevel = 0,
      _successStreak = 0;
  bool _appActive = true,
      _disposed = false,
      _batchRestPending = false,
      _hasUnseenUpdate = false,
      _followingTabVisible = false;
  DateTime? _lastStarted, _manualLastStarted, _pausedUntil;
  Future<void>? _running;
  Completer<void>? _manual;
  FeedState state = const FeedState();
  bool get isRefreshing => _manual != null || _total > 0;
  // 供扩展内状态发布时触发监听，避免扩展直接访问受保护成员。
  void _notify() => notifyListeners();
  bool get _stopped => _disposed || !_appActive || _manual != null;
  static bool _isActiveState(AppLifecycleState? s) =>
      s == null ||
      (s != AppLifecycleState.paused && s != AppLifecycleState.detached);
  bool isNewVideo(String bvid) => _newVideoIds.contains(bvid);
  void markVideoViewed(String bvid) {
    if (_newVideoIds.remove(bvid)) notifyListeners();
  }

  bool get hasUnseenUpdate => _hasUnseenUpdate;
  void setFollowingTabVisible(bool visible) {
    _followingTabVisible = visible;
    if (visible && _hasUnseenUpdate) {
      _hasUnseenUpdate = false;
      notifyListeners();
    }
  }

  /// Start the application-wide background refresher, independently of pages.
  void startBackground(Subscriptions store, AuthorService service) {
    if (_store != null) return;
    _store = store;
    _service = service;
    _appActive = _isActiveState(WidgetsBinding.instance.lifecycleState);
    store.addListener(_subscriptionsChanged);
    WidgetsBinding.instance.addObserver(this);
    // 首次触发延后 5–15 秒，避开首屏请求高峰。
    _clearSchedule();
    if (!_stopped) _armTimer(Duration(seconds: 5 + _random.nextInt(11)));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = _isActiveState(state);
    if (active == _appActive) return;
    _appActive = active;
    active ? _kick() : _clearSchedule();
  }

  int _clearSchedule() {
    _timer?.cancel();
    _timer = null;
    return ++_version;
  }

  void _subscriptionsChanged() {
    final store = _store;
    if (store != null) {
      _pruneRetries(store.contains);
      _kick();
    }
  }

  void _kick() {
    if (_store == null || _stopped || _running != null) return;
    _clearSchedule();
    _batchRestPending = false;
    final store = _store!, service = _service!;
    unawaited(
      _running = _runRefresh(store, service, manual: false).whenComplete(() {
        _running = null;
        if (_disposed || _store == null || _manual != null) return;
        final rest = _batchRestPending;
        _batchRestPending = false;
        // 本轮达到批次上限仍有余下到期作者，先随机歇息 20–30 秒再继续下一批。
        if (rest && _appActive) {
          _clearSchedule();
          _armTimer(Duration(seconds: 20 + _random.nextInt(11)));
        } else {
          unawaited(_scheduleNext());
        }
      }),
    );
  }

  bool _scheduleBlocked(Subscriptions store) =>
      _stopped || _running != null || _store != store;
  void _armTimer(Duration wait) => _timer = Timer(wait, () {
    _timer = null;
    _kick();
  });
  Future<void> _scheduleNext() async {
    final version = _clearSchedule(), store = _store;
    if (store == null || _scheduleBlocked(store)) return;
    try {
      await store.load();
      final snapshot = await store.loadFeedSnapshot();
      if (version != _version || _scheduleBlocked(store)) return;
      final now = DateTime.now(),
          next = _nextDueAt(store.authors, snapshot, now);
      if (next == null) return;
      final wait = next.difference(now);
      _armTimer(
        wait <= Duration.zero ? const Duration(milliseconds: 50) : wait,
      );
    } catch (error) {
      if (version != _version || _disposed) return;
      AppError.from(error).log('读取订阅缓存');
      _armTimer(const Duration(seconds: 15));
    }
  }

  DateTime _dueAt(int id, FeedCache snapshot, DateTime now) {
    final retry = _retryAfter[id], updated = snapshot.updatedAt[id];
    if (retry != null) return retry;
    if (updated == null ||
        !snapshot.videos.containsKey(id) ||
        updated.isAfter(now)) {
      return now;
    }
    return updated
        .add(_checkPeriod)
        .add(Duration(milliseconds: _authorOffsetMs(id)));
  }

  List<Author> _dueAuthors(
    List<Author> authors,
    FeedCache snapshot,
    DateTime now,
  ) => [
    for (final a in authors)
      if (!_dueAt(a.id, snapshot, now).isAfter(now)) a,
  ]..sort((a, b) => compareAuthorUpdatedAt(snapshot, a, b));
  DateTime? _nextDueAt(List<Author> authors, FeedCache snapshot, DateTime now) {
    DateTime? next;
    for (final a in authors) {
      final due = _dueAt(a.id, snapshot, now);
      if (next == null || due.isBefore(next)) next = due;
    }
    final paused = _pausedUntil;
    return next == null || paused == null || !paused.isAfter(next)
        ? next
        : paused;
  }

  bool _manualDue(Author author, FeedCache snapshot, DateTime now, bool force) {
    if (force) return true;
    final retry = _retryAfter[author.id],
        updated = snapshot.updatedAt[author.id],
        age = updated == null ? null : now.difference(updated);
    return (retry == null || !retry.isAfter(now)) &&
        (_hasFailure(author.id) ||
            !snapshot.videos.containsKey(author.id) ||
            age == null ||
            age.isNegative ||
            age >= _checkPeriod);
  }

  @override
  void dispose() {
    _disposed = true;
    final job = _manual;
    _manual = null;
    if (job != null && !job.isCompleted) job.complete();
    _version++;
    _timer?.cancel();
    _timer = null;
    final store = _store;
    if (store != null) {
      store.removeListener(_subscriptionsChanged);
      WidgetsBinding.instance.removeObserver(this);
    }
    _batchRestPending = false;
    _store = null;
    _service = null;
    super.dispose();
  }

  /// Restore local data only; opening the page must not fetch author videos.
  Future<void> loadCached(Subscriptions store) async {
    if (isRefreshing) return;
    try {
      await store.load();
      final snapshot = await store.loadFeedSnapshot();
      if (_disposed || isRefreshing) return;
      final videos = latestVideos(store.authors, snapshot.videos);
      _newVideoIds.retainAll(videos.map((v) => v.bvid).toSet());
      state = FeedState(authors: store.authors, videos: videos);
    } catch (error) {
      if (_disposed || isRefreshing) return;
      AppError.from(error).log('读取订阅缓存');
      state = FeedState(
        authors: store.authors,
        videos: state.videos,
        failed: true,
      );
    }
    notifyListeners();
  }

  // 手动刷新等待后台当前作者结束，再强制全量刷新所有作者；重复请求复用同一个 Future。
  Future<void> refresh(
    Subscriptions store,
    AuthorService service, {
    bool force = false,
  }) {
    final existing = _manual;
    if (existing != null) return existing.future;
    final completer = _manual = Completer<void>();
    _clearSchedule();
    unawaited(() async {
      try {
        final running = _running;
        if (running != null) await running;
        if (!_disposed) {
          await _runRefresh(store, service, manual: true, force: force);
        }
        if (!completer.isCompleted) completer.complete();
      } catch (error, stackTrace) {
        if (!completer.isCompleted) completer.completeError(error, stackTrace);
      } finally {
        if (identical(_manual, completer)) _manual = null;
        _kick();
      }
    }());
    return completer.future;
  }
}
