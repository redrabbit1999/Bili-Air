import 'dart:math';

import '../../../errors/app_error.dart';
import '../../../shared/bilibili_client.dart';
import '../../../shared/json_helpers.dart';
import '../../../shared/popular_video.dart';
import '../../following/feed_refresh_policy.dart';
import '../../following/subscriptions.dart';
import '../../history/playback_history.dart';

// 以本地播放历史和订阅作者最新视频为种子各半抽取相关视频，排除种子本身，不足时以首页推荐与热门兜底混合。

typedef _SeedPools = ({
  List<PopularVideo> history,
  List<PopularVideo> subscription,
});

class RecommendationService {
  static const _seedTargetCount = 30,
      _fallbackTargetCount = 12,
      _maxSeedRounds = 3;

  final _client = const BilibiliClient();
  final _random = Random();
  var _refreshIndex = 0, _popularPage = 1;
  final _usedRelatedSeeds = <String>{},
      _usedHistorySeeds = <String>{},
      _usedSubscriptionSeeds = <String>{};

  Future<List<PopularVideo>> fetchFreshVideos({
    required Set<String> seenVideoIds,
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent()) return [];
    final pools = (
      history: await _loadSeeds(() async {
        await playbackHistory.load();
        return playbackHistory.videos;
      }),
      subscription: await _loadSeeds(() async {
        await subscriptions.load();
        return latestVideos(
          subscriptions.authors,
          (await subscriptions.loadFeedSnapshot()).videos,
        );
      }),
    );
    if (!isCurrent()) return [];
    final historyIds = _idsOf(pools.history),
        subscriptionIds = _idsOf(pools.subscription);
    final seedIds = {...historyIds, ...subscriptionIds};
    _usedHistorySeeds.retainAll(historyIds);
    _usedSubscriptionSeeds.retainAll(subscriptionIds);
    final seen = {...seenVideoIds}, videos = <PopularVideo>[];
    Object? firstError;
    StackTrace? firstStack;

    Future<bool> collect(Future<List<PopularVideo>> Function() fetch) async {
      if (!isCurrent()) return false;
      try {
        final items = await fetch();
        if (!isCurrent()) return false;
        for (final video in items) {
          if (video.isPaid == true ||
              seen.contains(video.bvid) ||
              seedIds.contains(video.bvid)) {
            continue;
          }
          seen.add(video.bvid);
          videos.add(video);
        }
      } catch (error, stack) {
        if (!isCurrent()) return false;
        if (error is BilibiliException && error.isRiskControl) rethrow;
        firstError ??= error;
        firstStack ??= stack;
      }
      return isCurrent();
    }

    final requestedSeeds = <String>{};
    for (
      var round = 0;
      round < _maxSeedRounds && videos.length < _seedTargetCount;
      round++
    ) {
      final seeds = _takeRoundSeeds(pools);
      if (seeds.isEmpty) break;
      for (final seed in seeds) {
        if (requestedSeeds.add(seed) &&
            !await collect(() => _fetchRelated(seed))) {
          return [];
        }
      }
    }

    final topUpTarget = pools.history.isEmpty && pools.subscription.isEmpty
        ? _fallbackTargetCount
        : _seedTargetCount;
    final fallbacks = [
      fetchVideos,
      () => _fetchFallback(seen, requestedSeeds),
      _fetchPopular,
    ];
    for (final fetch in fallbacks) {
      if (videos.length >= topUpTarget) break;
      if (!await collect(fetch)) return [];
    }
    if (!isCurrent()) return [];
    if (videos.isEmpty && firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStack!);
    }
    videos.shuffle(_random);
    return videos.take(30).toList();
  }

  // 推荐不足时从已见视频中抽取一个未当过相关种子的视频补抽相关视频，全部用过则清空后重抽。
  Future<List<PopularVideo>> _fetchFallback(
    Set<String> seen,
    Set<String> requested,
  ) {
    final seed = _pickSeed([
      for (final bvid in seen)
        if (!requested.contains(bvid)) bvid,
    ], _usedRelatedSeeds);
    if (seed == null) return Future.value(const []);
    requested.add(seed);
    return _fetchRelated(seed);
  }

  Future<List<PopularVideo>> _loadSeeds(
    Future<Iterable<PopularVideo>> Function() task,
  ) async {
    try {
      final ids = <String>{};
      return [
        for (final video in await task())
          if (video.isPaid != true &&
              video.bvid.isNotEmpty &&
              ids.add(video.bvid))
            video,
      ];
    } catch (error) {
      AppError.from(error).log('读取推荐种子');
      return const [];
    }
  }

  // 每轮最多取两个种子：两池皆非空时各取一个，仅一侧非空时从该侧取两个。
  List<String> _takeRoundSeeds(_SeedPools pools) {
    final hasHistory = pools.history.isNotEmpty,
        hasSub = pools.subscription.isNotEmpty;
    final pool = hasHistory ? pools.history : pools.subscription,
        used = hasHistory ? _usedHistorySeeds : _usedSubscriptionSeeds;
    final seeds = hasHistory && hasSub
        ? [
            _takeSeed(pools.history, _usedHistorySeeds),
            _takeSeed(pools.subscription, _usedSubscriptionSeeds),
          ]
        : [_takeSeed(pool, used), _takeSeed(pool, used)];
    return {for (final seed in seeds) ?seed}.toList();
  }

  String? _takeSeed(List<PopularVideo> pool, Set<String> used) =>
      _pickSeed(pool.map((video) => video.bvid), used);

  // 从候选中随机抽取一个未用过的种子；全部用过时清空已用记录后重抽，无候选时返回 null。
  String? _pickSeed(Iterable<String> candidates, Set<String> used) {
    final pool = candidates.toList();
    if (pool.isEmpty) return null;
    var available = [
      for (final id in pool)
        if (!used.contains(id)) id,
    ];
    if (available.isEmpty) {
      used.clear();
      available = pool;
    }
    final seed = available[_random.nextInt(available.length)];
    used.add(seed);
    return seed;
  }

  Future<List<PopularVideo>> fetchVideos() async {
    final index = ++_refreshIndex;
    final query = await _client.sign({
      'fresh_type': '4',
      'ps': '30',
      'fresh_idx': '$index',
      'fresh_idx_1h': '$index',
      'brush': '$index',
      'web_location': '1430650',
    });
    final data = await _client.get(
      '/x/web-interface/wbi/index/top/feed/rcmd',
      query,
    );
    final map = _requireMap(data, 'item', '推荐视频响应格式错误');
    return _parseVideos(asJsonList(map['item']), homepage: true);
  }

  Future<List<PopularVideo>> _fetchRelated(String bvid) async {
    final data = await _client.get('/x/web-interface/archive/related', {
      'bvid': bvid,
    });
    if (data is! List) throw const FormatException('相关视频响应格式错误');
    return _parseVideos(data);
  }

  Future<List<PopularVideo>> _fetchPopular() async {
    final page = _popularPage++;
    final data = await _client.get('/x/web-interface/popular', {
      'pn': '$page',
      'ps': '20',
    });
    final map = _requireMap(data, 'list', '热门视频响应格式错误');
    final items = asJsonList(map['list']);
    if ((map['no_more'] == true || items.isEmpty) && _popularPage == page + 1) {
      _popularPage = 1;
    }
    return _parseVideos(items);
  }

  // 校验响应为包含指定列表字段的 Map，返回规范化后的 Map 供后续解析。
  Map<String, dynamic> _requireMap(Object? data, String key, String message) {
    if (data is! Map || data[key] is! List) throw FormatException(message);
    return asJsonMap(data);
  }

  List<PopularVideo> _parseVideos(
    List<dynamic> items, {
    bool homepage = false,
  }) {
    bool valid(Map<String, dynamic> item) {
      final owner = item['owner'], stat = item['stat'];
      return (!homepage || item['goto'] == 'av') &&
          item['bvid'] is String &&
          (item['bvid'] as String).isNotEmpty &&
          item['title'] is String &&
          item['pic'] is String &&
          owner is Map<String, dynamic> &&
          owner['name'] is String &&
          _optional<int>(owner['mid']) &&
          _optional<String>(owner['face']) &&
          stat is Map<String, dynamic> &&
          stat['view'] is int &&
          _optional<int>(item['cid']) &&
          _optional<String>(item['desc']) &&
          _optional<int>(item['pubdate']);
    }

    return items
        .whereType<Map<String, dynamic>>()
        .where(valid)
        .map(PopularVideo.fromJson)
        .toList();
  }
}

bool _optional<T>(Object? value) => value == null || value is T;
Set<String> _idsOf(Iterable<PopularVideo> videos) => {
  for (final video in videos) video.bvid,
};
