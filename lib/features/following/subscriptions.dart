import '../../shared/author.dart';
import '../../shared/background_json.dart';
import '../../shared/popular_video.dart';
import '../../shared/prefs_store.dart';

// 管理本地作者订阅和动态缓存。
final subscriptions = Subscriptions();

class FeedCache {
  FeedCache({
    required this.videos,
    required this.updatedAt,
    Map<int, DateTime>? authorUpdatedAt,
  }) : authorUpdatedAt = authorUpdatedAt ?? {};
  final Map<int, List<PopularVideo>> videos;
  final Map<int, DateTime> updatedAt, authorUpdatedAt;
}

Map<int, DateTime> _parseDates(Object? raw) => {
  if (raw is Map)
    for (final entry in raw.entries)
      if (int.tryParse('${entry.key}') case final id?)
        if (entry.value is int)
          id: DateTime.fromMillisecondsSinceEpoch(entry.value as int),
};

Map<int, List<PopularVideo>> _parseVideos(Map<dynamic, dynamic> raw) => {
  for (final entry in raw.entries)
    ?int.tryParse('${entry.key}'): [
      for (final item in entry.value as List<dynamic>)
        PopularVideo.fromJson(item as Map<String, dynamic>),
    ],
};

class Subscriptions extends PrefsJsonStore {
  Subscriptions({super.preferencesLoader}) : super('subscribed_authors');
  final Map<int, Author> _authors = {};
  List<Author> get authors => List.unmodifiable(_authors.values);
  bool contains(int id) => _authors.containsKey(id);
  Future<void> load() => ensureLoaded();

  @override
  void restoreFromJson(Object? decoded) {
    _authors.clear();
    if (decoded is List) {
      for (final item in decoded) {
        final author = Author.fromJson(item as Map<String, dynamic>);
        _authors[author.id] = author;
      }
    }
  }

  Future<void> _saveAuthors(
    Map<int, Author> updated,
    String failureMessage,
  ) async {
    final previous = Map<int, Author>.of(_authors);
    await persistJsonWithRollback(
      () => _authors
        ..clear()
        ..addAll(updated),
      () => _authors
        ..clear()
        ..addAll(previous),
      [for (final item in updated.values) item.toJson()],
      errorMessage: failureMessage,
    );
  }

  Future<void> toggle(Author author) async {
    await load();
    final updated = Map<int, Author>.of(_authors);
    if (updated.containsKey(author.id)) {
      updated.remove(author.id);
    } else {
      updated[author.id] = author;
    }
    await _saveAuthors(updated, '保存订阅失败');
  }

  // 仅更新仍在订阅列表中的作者，避免刷新期间取消订阅后被重新添加。
  Future<void> updateAuthor(Author author) async {
    await load();
    final previous = _authors[author.id];
    if (previous == null ||
        (previous.name == author.name &&
            previous.avatar == author.avatar &&
            previous.fans == author.fans)) {
      return;
    }
    await _saveAuthors(
      Map<int, Author>.of(_authors)..[author.id] = author,
      '保存作者信息失败',
    );
  }

  Future<FeedCache> loadFeedSnapshot() async {
    final empty = FeedCache(videos: {}, updatedAt: {});
    final raw = (await preferencesLoader()).getString(
      'subscription_feed_cache',
    );
    if (raw == null) return empty;
    try {
      final data = (await decodeJsonInBackground(raw)) as Map<String, dynamic>;
      final isVersioned =
          (data['version'] == 2 || data['version'] == 3) &&
          data['videos'] is Map;
      final videoData = isVersioned
          ? Map<String, dynamic>.from(data['videos'] as Map)
          : data;
      return FeedCache(
        videos: _parseVideos(videoData),
        updatedAt: isVersioned ? _parseDates(data['updatedAt']) : {},
        authorUpdatedAt: isVersioned
            ? _parseDates(data['authorUpdatedAt'])
            : {},
      );
    } catch (error) {
      if (error is! FormatException && error is! TypeError) rethrow;
      return empty;
    }
  }

  Map<String, int> _datesToJson(
    Map<int, DateTime> source,
    bool Function(int id) keep,
  ) => {
    for (final entry in source.entries)
      if (contains(entry.key) && keep(entry.key))
        '${entry.key}': entry.value.millisecondsSinceEpoch,
  };
  Future<void> saveFeedSnapshot(FeedCache cache) {
    final data = {
      'version': 3,
      'videos': {
        for (final entry in cache.videos.entries)
          if (contains(entry.key))
            '${entry.key}': [for (final video in entry.value) video.toJson()],
      },
      'updatedAt': _datesToJson(cache.updatedAt, cache.videos.containsKey),
      'authorUpdatedAt': _datesToJson(cache.authorUpdatedAt, (_) => true),
    };
    return enqueueWrite((prefs) async {
      final encoded = await encodeJsonInBackground(data);
      if (!await prefs.setString('subscription_feed_cache', encoded)) {
        throw StateError('保存订阅视频失败');
      }
    });
  }
}
