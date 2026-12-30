import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../../shared/author.dart';
import '../../../shared/bilibili_client.dart';
import '../../../shared/json_helpers.dart';
import '../../../shared/popular_video.dart';

// 获取作者资料与投稿列表：按排序方式分页请求，失败后轮换投稿接口，并按付费标记过滤投稿。

// 作者投稿排序方式及其在网页、客户端和备用接口中的参数值。
enum AuthorVideoSort {
  latest('最新发布', 'pubdate', 'pubdate'),
  views('最多播放', 'click', 'views');

  const AuthorVideoSort(this.label, this.order, this.keywordOrder);

  final String label, order, keywordOrder;
}

class AuthorVideoPage {
  const AuthorVideoPage({required this.videos, required this.hasMore});

  final List<PopularVideo> videos;
  final bool hasMore;
}

class AuthorService {
  const AuthorService({this.request});

  final BilibiliRequest? request;

  // 与 PipePipe 一样在失败后为后续请求轮换投稿接口：
  // 0 网页投稿（带付费标记），1 客户端游标（带角标），2 关键词投稿（不返回付费标记）。
  static int _videoApiMode = 0;
  static final Map<int, Map<AuthorVideoSort, Map<int, int>>> _clientCursors =
      {};

  BilibiliClient get _client => BilibiliClient(request: request);

  // [gentle] 用于后台刷新：失败后不立即重试，避免放大风控。
  Future<Author> fetchAuthor(int id, {bool gentle = false}) async {
    final mode = _videoApiMode;
    final data = asJsonMap(
      await _retryUserRequest(
        mode,
        () => _client.get('/x/web-interface/card', {
          'mid': '$id',
          'photo': 'true',
        }),
        retry: !gentle,
      ),
    );
    final card = asJsonMap(data['card']);
    final name = card['name'];
    if (name is! String || name.trim().isEmpty) {
      throw const FormatException('作者资料缺少名称');
    }
    final fans = asJsonInt(data['follower'] ?? card['fans']);
    final videoCount =
        _parseNonNegativeCount(data['archive_count']) ??
        _parseNonNegativeCount(card['archive_count']);
    return Author(
      id: id,
      name: name,
      avatar: httpsUrl(card['face'] as String? ?? ''),
      fans: fans != null && fans >= 0 ? fans : null,
      videoCount: videoCount,
    );
  }

  Future<List<PopularVideo>> fetchVideos(
    Author author, {
    bool gentle = false,
  }) async => (await fetchVideoPage(author, 1, gentle: gentle)).videos;

  // [gentle] 关闭立即重试，供后台刷新避免放大风控。
  Future<AuthorVideoPage> fetchVideoPage(
    Author author,
    int page, {
    AuthorVideoSort sort = AuthorVideoSort.latest,
    bool gentle = false,
  }) async {
    if (page < 1) throw ArgumentError.value(page, 'page');
    final mode = _videoApiMode;
    return _retryUserRequest(
      mode,
      () => switch (mode) {
        0 => _fetchSignedPage(
          author,
          page,
          path: '/x/space/wbi/arc/search',
          query: {
            'mid': '${author.id}',
            'pn': '$page',
            'ps': '25',
            'order': sort.order,
            'order_avoided': 'true',
            'platform': 'web',
            'web_location': '333.1387',
            ...webDeviceParameters(),
          },
          listOf: (data) => asJsonList(asJsonMap(data['list'])['vlist']),
          totalKey: 'count',
          sizeKey: 'ps',
        ),
        1 => _fetchClientVideos(author, page, sort),
        // 关键词投稿接口不返回充电专属等付费标记，无标记的条目按规则保留。
        _ => _fetchSignedPage(
          author,
          page,
          path: '/x/series/recArchivesByKeywords',
          query: {
            'mid': '${author.id}',
            'keywords': '',
            'orderby': sort.keywordOrder,
            'pn': '$page',
            'ps': '20',
            ...webDeviceParameters(),
          },
          listOf: (data) => asJsonList(data['archives']),
          totalKey: 'total',
          sizeKey: 'size',
        ),
      },
      retry: !gentle,
    );
  }

  // 失败后重试一次，仍失败则重新生成设备参数并为后续请求轮换作者接口。
  Future<T> _retryUserRequest<T>(
    int mode,
    Future<T> Function() request, {
    bool retry = true,
  }) async {
    var blocked = false;
    for (var attempt = 0; ; attempt++) {
      try {
        final result = await request();
        if (blocked) regenerateBilibiliDevice();
        return result;
      } on BilibiliException catch (error) {
        blocked = blocked || error.isRiskControl;
        if (!retry ||
            attempt == 1 ||
            (error.statusCode != null && !error.isRiskControl)) {
          regenerateBilibiliDevice();
          if (_videoApiMode == mode) _videoApiMode = (mode + 1) % 3;
          rethrow;
        }
      }
    }
  }

  // 统一完成签名请求、解析分页元数据并按列表付费标记过滤。
  Future<AuthorVideoPage> _fetchSignedPage(
    Author author,
    int page, {
    required String path,
    required Map<String, String> query,
    required List<dynamic> Function(Map<String, dynamic> data) listOf,
    required String totalKey,
    required String sizeKey,
  }) async {
    final data = asJsonMap(await _client.get(path, await _client.sign(query)));
    final list = listOf(data);
    final meta = asJsonMap(data['page']);
    final total = asJsonInt(meta[totalKey]), size = asJsonInt(meta[sizeKey]);
    final pageSize = size != null && size > 0 ? size : 20;
    final hasMore =
        list.isNotEmpty &&
        (total != null ? page * pageSize < total : list.length >= pageSize);
    return _buildPage(author, list, hasMore);
  }

  Future<AuthorVideoPage> _fetchClientVideos(
    Author author,
    int page,
    AuthorVideoSort sort,
  ) async {
    final cursors = _clientCursors
        .putIfAbsent(author.id, () => {})
        .putIfAbsent(sort, () => {});
    if (page > 1 && !cursors.containsKey(page)) {
      throw StateError('缺少作者投稿分页游标，请重新加载');
    }
    final params = <String, String>{
      'vmid': '${author.id}',
      if (page > 1) 'aid': '${cursors[page]}',
      'order': sort.order,
      'mobi_app': 'android',
      'ts': '${DateTime.now().millisecondsSinceEpoch ~/ 1000}',
      'appkey': '1d8b6e7d45233436',
    };
    final keys = params.keys.toList()..sort();
    final query = keys
        .map(
          (key) =>
              '${Uri.encodeQueryComponent(key)}=${Uri.encodeQueryComponent(params[key]!)}',
        )
        .join('&');
    params['sign'] = md5
        .convert(utf8.encode('${query}560c52ccd288fed045859ed18bffd973'))
        .toString();
    final data = asJsonMap(
      await _client.get(
        '/x/v2/space/archive/cursor',
        params,
        host: 'app.bilibili.com',
      ),
    );
    final items = asJsonList(data['item']);
    // 订阅刷新也会请求第一页，不应清除作者页正在使用的后续游标。
    if (items.isNotEmpty) {
      final last = asJsonMap(items.last);
      final aid =
          asJsonInt(last['param'] ?? last['aid']) ??
          bilibiliAidFromBvid(last['bvid'] as String? ?? '');
      if (aid != null && aid > 0) cursors[page + 1] = aid;
    }
    return _buildPage(
      author,
      items,
      items.isNotEmpty && cursors.containsKey(page + 1),
    );
  }

  AuthorVideoPage _buildPage(
    Author author,
    List<dynamic> items,
    bool hasMore,
  ) => AuthorVideoPage(
    videos: _parseVideos(
      author,
      items,
    ).where((video) => video.isPaid != true).toList(),
    hasMore: hasMore,
  );

  List<PopularVideo> _parseVideos(Author author, List<dynamic> list) {
    final videos = <PopularVideo>[];
    for (final item in list) {
      // 跳过结构异常或缺少关键字段的条目，避免单个脏数据打崩整页。
      if (item is! Map) continue;
      final json = asJsonMap(item);
      final bvid = json['bvid'], title = json['title'];
      if (bvid is! String ||
          bvid.trim().isEmpty ||
          title is! String ||
          title.trim().isEmpty) {
        continue;
      }
      final owner = asJsonMap(json['owner']), stat = asJsonMap(json['stat']);
      final ownerId =
          asJsonInt(json['mid']) ?? asJsonInt(owner['mid']) ?? author.id;
      final cover = json['pic'] ?? json['cover'];
      final authorName = json['author'], ownerName = owner['name'];
      videos.add(
        PopularVideo(
          bvid: bvid,
          title: title,
          cover: httpsUrl(cover is String ? cover : ''),
          author: authorName is String
              ? authorName
              : ownerName is String
              ? ownerName
              : author.name,
          authorId: ownerId,
          authorAvatar: ownerId == author.id ? author.avatar : '',
          views: asJsonInt(json['play'] ?? stat['view']) ?? 0,
          cid: asJsonInt(json['cid']) ?? asJsonInt(json['first_cid']),
          durationSeconds:
              PopularVideo.parseDurationSeconds(json['length']) ??
              PopularVideo.parseDurationSeconds(json['duration']),
          publishedAt:
              asJsonInt(json['created']) ??
              asJsonInt(json['pubdate']) ??
              asJsonInt(json['ctime']) ??
              0,
          isPaid: PopularVideo.paidFromJson(json),
          episodeCount: PopularVideo.episodeCountFromJson(json),
        ),
      );
    }
    return videos;
  }
}

// 解析非负计数字段：支持数字或可解析的字符串，缺失、无法解析或负数都视为无数据。
int? _parseNonNegativeCount(Object? raw) {
  final value = asJsonInt(raw);
  return value != null && value >= 0 ? value : null;
}
