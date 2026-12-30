import '../../shared/popular_video.dart';
import '../../shared/prefs_store.dart';

// 管理本地播放历史记录及其状态通知。

final playbackHistory = PlaybackHistory();

class PlaybackHistory extends PrefsJsonStore {
  PlaybackHistory({
    super.preferencesLoader,
    String storageKey = 'playback_history',
  }) : super(storageKey);
  final List<PopularVideo> _videos = [];
  List<PopularVideo> get videos => List.unmodifiable(_videos);
  Future<void> load() => ensureLoaded();

  @override
  void restoreFromJson(Object? decoded) {
    final videos = [
      if (decoded is List)
        for (final item in decoded)
          PopularVideo.fromJson(item as Map<String, dynamic>),
    ];
    _videos
      ..clear()
      ..addAll(videos);
  }

  Future<void> record(PopularVideo video) async {
    await load();
    final updated = List<PopularVideo>.of(_videos)
      ..removeWhere((item) => item.bvid == video.bvid)
      ..insert(0, video);
    await _persist(updated, '保存播放历史失败');
  }

  Future<void> clear() async {
    await load();
    await _persist(const [], '清除播放历史失败');
  }

  // 先替换内存列表再持久化，写入失败时回滚为旧列表并通知监听者。
  Future<void> _persist(List<PopularVideo> next, String errorMessage) {
    final previous = List<PopularVideo>.of(_videos);
    void apply(List<PopularVideo> items) => _videos
      ..clear()
      ..addAll(items);
    return persistJsonWithRollback(() => apply(next), () => apply(previous), [
      for (final item in next) item.toJson(),
    ], errorMessage: errorMessage);
  }
}
