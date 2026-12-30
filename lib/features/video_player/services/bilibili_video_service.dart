import 'package:flutter/foundation.dart';

import '../../../shared/bilibili_client.dart';
import '../../../shared/cache/memory_cache_registry.dart';
import '../../../shared/popular_video.dart';
import 'playback_candidates.dart';
import 'video_service.dart';

// B 站视频来源服务：获取视频详情、分集、单播放候选（解析 https 去重且非 mcdn 优先的 DASH 音视频直链与共用请求头）、按偏好高度选择清晰度、按列表付费标记过滤的相关视频，并短期缓存 DASH 播放解析结果。

// DASH 轨道：解析 https 去重且非 mcdn 优先的候选地址、编码、码率与分辨率信息。
class DashTrack {
  const DashTrack({
    required this.urls,
    required this.codec,
    required this.bandwidth,
    this.width = 0,
    this.height = 0,
    this.qualityId = 0,
  });
  final List<Uri> urls;
  final String codec;
  final int bandwidth, width, height, qualityId;

  factory DashTrack.fromJson(Map<String, dynamic> json) {
    final backups = json['backupUrl'] ?? json['backup_url'];
    final urls =
        [json['baseUrl'] ?? json['base_url'], if (backups is List) ...backups]
            .whereType<String>()
            .map(Uri.tryParse)
            .nonNulls
            .toSet()
            .where((u) => u.scheme == 'https' && u.host.isNotEmpty)
            .toList();
    if (urls.isEmpty) throw const FormatException('没有可用的 DASH 地址');
    bool isMcdn(Uri u) =>
        u.host.contains('mcdn.bilivideo') ||
        u.host.contains('mountaintoys') ||
        u.queryParameters['os'] == 'mcdn';
    final codec = json['codecs'];
    if (codec is! String || !RegExp(r'^[A-Za-z0-9.\-]+$').hasMatch(codec)) {
      throw const FormatException('DASH 编码信息无效');
    }
    int intOf(Object? value) => (value as num?)?.toInt() ?? 0;
    return DashTrack(
      urls: [...urls.where((u) => !isMcdn(u)), ...urls.where(isMcdn)],
      codec: codec,
      bandwidth: intOf(json['bandwidth']),
      width: intOf(json['width']),
      height: intOf(json['height']),
      qualityId: intOf(json['id']),
    );
  }
}

// 解析码流列表；某个码流缺少有效地址或编码信息时跳过，继续检查其他码流。
List<DashTrack> _parseTracks(Object? value) {
  final tracks = <DashTrack>[];
  if (value is! List) return tracks;
  for (final item in value) {
    if (item is! Map) continue;
    try {
      tracks.add(DashTrack.fromJson(Map<String, dynamic>.from(item)));
    } on FormatException {
      /* 跳过无效码流 */
    }
  }
  return tracks;
}

// 单个清晰度高度档位及其对应的最佳 DASH 视频轨道。
typedef _DashVariant = ({int height, DashTrack track});

// 最近解析的 DASH 播放缓存：保留各清晰度最佳轨道与音轨，短期重进时复用。
class _CachedDashPlayback {
  _CachedDashPlayback(this.variants, this.audio)
    : expiresAt = DateTime.now().add(_dashCacheTtl);
  final List<_DashVariant> variants;
  final DashTrack? audio;
  final DateTime expiresAt;
}

const _dashCacheLimit = 8, _dashCacheTtl = Duration(minutes: 8);
final _dashCache = _createDashCache();
Map<String, _CachedDashPlayback> _createDashCache() {
  final cache = <String, _CachedDashPlayback>{};
  MemoryCacheRegistry.registerOnce(Object(), ({bool clearAll = false}) {
    if (clearAll) {
      cache.clear();
      return;
    }
    final now = DateTime.now();
    cache.removeWhere((_, entry) => !now.isBefore(entry.expiresAt));
  });
  return cache;
}

const _qnHeights = {
  127: 4320,
  126: 2160,
  125: 2160,
  120: 2160,
  116: 1080,
  112: 1080,
  80: 1080,
  74: 720,
  64: 720,
  32: 480,
  16: 360,
  15: 240,
  6: 240,
};

// 将 DASH 视频轨道映射到标准清晰度高度档位：优先按 B 站官方 qn 映射，未知 qn 回退到按短边归档的尺寸分档。
int _dashQualityHeight(int qn, int width, int height) {
  final tier =
      _qnHeights[qn] ?? qualityTierForSize(width.toDouble(), height.toDouble());
  if (tier > 0) return tier;
  return width > 0 && height > 0
      ? (width < height ? width : height)
      : (height > 0 ? height : width);
}

// 选出目标清晰度：不超过偏好高度的最高档，默认最高档。
_DashVariant _pickVariant(
  List<_DashVariant> variants, {
  int preferredHeight = 0,
}) {
  if (preferredHeight <= 0) return variants.first;
  return variants.firstWhere(
    (v) => v.height <= preferredHeight,
    orElse: () => variants.last,
  );
}

// DASH 音视频轨共用的请求头，保证视频与外挂音频请求的 Referer 和 UA 一致。
final dashRequestHeaders = Map<String, String>.unmodifiable({
  'Referer': 'https://www.bilibili.com/',
  'User-Agent': bilibiliUserAgent,
});

class BilibiliVideoService extends VideoService {
  const BilibiliVideoService({this.request});
  final BilibiliRequest? request;
  BilibiliClient get _client => BilibiliClient(request: request);

  Future<dynamic> _get(String path, Map<String, String> query) async {
    final timer = Stopwatch()..start();
    try {
      return await _client.get(path, query);
    } finally {
      if (kDebugMode) {
        const names = {
          '/x/web-interface/wbi/view': '视频详情',
          '/x/player/pagelist': '分集',
          '/x/player/wbi/playurl': '播放地址',
        };
        debugPrint(
          '[timing] ${names[path] ?? '相关视频'}: ${timer.elapsedMilliseconds}ms',
        );
      }
    }
  }

  @override
  Future<VideoDetails> fetchDetails(
    String bvid, {
    PopularVideo? initialVideo,
  }) async {
    if (initialVideo?.bvid == bvid && initialVideo?.isPaid == true) {
      throw const PaidVideoException();
    }
    final data = await _get('/x/web-interface/wbi/view', {'bvid': bvid});
    return VideoDetails.fromJson(data as Map<String, dynamic>);
  }

  @override
  Future<List<PopularVideo>> fetchRelated(String bvid) async {
    final data = await _get('/x/web-interface/archive/related', {'bvid': bvid});
    return (data as List<dynamic>)
        .map((item) => PopularVideo.fromJson(item as Map<String, dynamic>))
        .where((video) => video.isPaid != true)
        .toList();
  }

  Future<_CachedDashPlayback> _fetchDashPlayback(String bvid, int cid) async {
    final aid = bilibiliAidFromBvid(bvid);
    final data = await _get(
      '/x/player/wbi/playurl',
      await _client.sign({
        if (aid != null) 'avid': '$aid',
        'bvid': bvid,
        'cid': '$cid',
        'qn': '127',
        'fnver': '0',
        'fnval': '4048',
        'fourk': '1',
        'try_look': '1',
        'web_location': '1315873',
        ...webDeviceParameters(),
      }),
    ) as Map<String, dynamic>;
    if (data['is_preview'] == 1 || data['is_preview'] == true) {
      throw const PaidVideoException();
    }
    final dash = data['dash'];
    if (dash is! Map) throw const FormatException('没有可用的 DASH 播放地址');
    final videos = _parseTracks(dash['video']),
        audios = _parseTracks(dash['audio']);
    int codecRank(DashTrack t) => t.codec.startsWith('avc1')
        ? 0
        : t.codec.startsWith('hev1') || t.codec.startsWith('hvc1')
        ? 1
        : 2;
    videos.sort((a, b) {
      final codec = codecRank(a).compareTo(codecRank(b));
      return codec != 0 ? codec : b.bandwidth.compareTo(a.bandwidth);
    });
    audios.removeWhere((track) => !track.codec.startsWith('mp4a'));
    audios.sort((a, b) => b.bandwidth.compareTo(a.bandwidth));
    final hasAudio =
        dash['audio'] is List && (dash['audio'] as List).isNotEmpty;
    if (videos.isEmpty || (hasAudio && audios.isEmpty)) {
      throw const FormatException('没有可用的 DASH 音视频轨道');
    }
    // 同一清晰度保留排序最靠前的编码与码率组合，再按标准高度档位、清晰度与码率降序排列。
    final bestByQuality = {for (final t in videos.reversed) t.qualityId: t};
    final variants = <_DashVariant>[];
    for (final MapEntry(key: qn, value: track) in bestByQuality.entries) {
      final h = _dashQualityHeight(qn, track.width, track.height);
      variants.add((height: h, track: track));
    }
    variants.sort((a, b) {
      final height = b.height.compareTo(a.height);
      if (height != 0) return height;
      final quality = b.track.qualityId.compareTo(a.track.qualityId);
      return quality != 0
          ? quality
          : b.track.bandwidth.compareTo(a.track.bandwidth);
    });
    return _CachedDashPlayback(variants, audios.isEmpty ? null : audios.first);
  }

  @override
  Future<PlaybackCandidate> fetchPlayback(
    String bvid,
    int cid, {
    int preferredHeight = 0,
  }) async {
    final key = '$bvid:$cid', existing = _dashCache[key];
    final fresh =
        existing != null && DateTime.now().isBefore(existing.expiresAt)
        ? existing
        : null;
    // 缓存未过期时直接复用并刷新 LRU 顺序；否则重新请求并按上限淘汰旧缓存。
    _dashCache.remove(key);
    final cached = fresh ?? await _fetchDashPlayback(bvid, cid);
    _dashCache[key] = cached;
    while (_dashCache.length > _dashCacheLimit) {
      _dashCache.remove(_dashCache.keys.first);
    }
    final chosen = _pickVariant(
      cached.variants,
      preferredHeight: preferredHeight,
    );
    return PlaybackCandidate(
      uri: chosen.track.urls.first,
      audioUri: cached.audio?.urls.first,
      headers: dashRequestHeaders,
    );
  }
}

const bilibiliVideoService = BilibiliVideoService();
