import '../../shared/popular_video.dart';

// 维护“全部播放”的连播队列：按顺序保存视频，并在已加载末尾按需拉取后续分页。

typedef PlaybackPageLoader = Future<PlaybackPage> Function();

class PlaybackPage {
  const PlaybackPage({required this.videos, required this.hasMore});

  final List<PopularVideo> videos;
  final bool hasMore;
}

// 视频详情页路由附加参数：入口视频与可选的连播队列。
class VideoRouteExtra {
  const VideoRouteExtra({this.video, this.queue});

  // 旧入口直接把 PopularVideo 作为 extra 传入，这里统一解析为附加参数。
  factory VideoRouteExtra.from(Object? extra) => switch (extra) {
    final VideoRouteExtra value => value,
    final PopularVideo video => VideoRouteExtra(video: video),
    _ => const VideoRouteExtra(),
  };

  final PopularVideo? video;
  final PlaybackQueue? queue;
}

class PlaybackQueue {
  PlaybackQueue({
    required List<PopularVideo> videos,
    this.loadMore,
    bool hasMore = false,
  }) {
    _hasMore = hasMore;
    videos.forEach(_append);
  }

  // 连续空页的上限，避免加载器持续返回重复或付费视频时无限请求。
  static const _maxEmptyPages = 10;

  final PlaybackPageLoader? loadMore;
  final List<PopularVideo> _videos = [];
  final Set<String> _bvids = {};
  bool _hasMore = false, _exhausted = false;
  Future<PopularVideo?>? _pending;

  bool _append(PopularVideo video) {
    if (video.isPaid == true || !_bvids.add(video.bvid)) return false;
    _videos.add(video);
    return true;
  }

  // 返回 currentBvid 之后的下一个视频；已加载列表用完时继续拉取分页，跳过重复与付费视频。
  Future<PopularVideo?> nextAfter(String currentBvid) async {
    for (var pending = _pending; pending != null; pending = _pending) {
      try {
        await pending;
      } catch (_) {}
    } // 上一轮拉取失败时按当前状态重新尝试。
    final index = _videos.indexWhere((video) => video.bvid == currentBvid);
    if (index < 0) return null;
    final next = index + 1;
    if (next < _videos.length) return _videos[next];
    if (!_hasMore || _exhausted || loadMore == null) return null;
    final future = _loadUntil(next);
    _pending = future;
    try {
      return await future;
    } finally {
      _pending = null;
    }
  }

  Future<PopularVideo?> _loadUntil(int next) async {
    var emptyPages = 0;
    while (next >= _videos.length) {
      if (!_hasMore || _exhausted || loadMore == null) return null;
      final page = await loadMore!();
      _hasMore = page.hasMore;
      if (!page.hasMore) _exhausted = true;
      final added = page.videos.where(_append).length;
      emptyPages = added > 0 ? 0 : emptyPages + 1;
      if (emptyPages >= _maxEmptyPages) {
        _exhausted = true;
        return null;
      }
    }
    return _videos[next];
  }
}
