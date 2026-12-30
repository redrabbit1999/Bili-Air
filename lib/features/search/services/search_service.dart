import '../../../shared/author.dart';
import '../../../shared/bilibili_client.dart';
import '../../../shared/json_helpers.dart';
import '../../../shared/popular_video.dart';
import '../../author/services/author_service.dart';

// 搜索匹配的作者和视频，获取搜索建议，并按列表付费标记过滤付费视频。

class SearchResults {
  const SearchResults({required this.videos, required this.hasMore});
  final List<PopularVideo> videos;
  final bool hasMore;
}

class SearchService {
  const SearchService({this.client = const BilibiliClient()});
  final BilibiliClient client;

  // 风控后轮换设备指纹并刷新匿名 Cookie，供后台重试使用新的身份。
  void handleRiskControl() {
    if (client.request != null) {
      return;
    }
    regenerateBilibiliDevice();
    BilibiliClient.resetAnonymousSession();
  }

  Future<List<Author>> findAuthors(String keyword) async {
    final data = _searchPayload(
      await client.get('/x/web-interface/search/type', {
        'search_type': 'bili_user',
        'keyword': keyword,
        'page': '1',
      }),
      formatMessage: '作者搜索结果格式错误',
    );
    final exact = <Author>[], partial = <Author>[], seen = <int>{};
    final normalizedKeyword = keyword.trim().toLowerCase();
    for (final rawItem in asJsonList(data['result'])) {
      final item = asJsonMap(rawItem), uname = item['uname'], mid = item['mid'];
      if (uname is! String || mid is! int || mid <= 0) {
        continue;
      }
      final name = _plainTitle(uname),
          normalizedName = name.trim().toLowerCase();
      if (normalizedKeyword.isEmpty ||
          !normalizedName.contains(normalizedKeyword) ||
          !seen.add(mid)) {
        continue;
      }
      (normalizedName == normalizedKeyword ? exact : partial).add(
        Author(id: mid, name: name, avatar: httpsUrl(_string(item['upic']))),
      );
    }
    return [...exact, ...partial];
  }

  Future<AuthorVideoPage> authorVideos(Author author, int page) =>
      AuthorService(request: client.request).fetchVideoPage(author, page);

  // 获取搜索关键词建议；关键词为空、响应结构不符时返回空列表。
  Future<List<String>> fetchSuggestions(String keyword) async {
    final term = keyword.trim();
    if (term.isEmpty) {
      return const [];
    }
    final data = await client.getRaw('/main/suggest', {
      'term': term,
    }, host: 's.search.bilibili.com');
    final suggestions = <String>[];
    for (final rawItem in asJsonList(asJsonMap(data['result'])['tag'])) {
      final value = _string(asJsonMap(rawItem)['value']).trim();
      if (value.isEmpty || suggestions.contains(value)) {
        continue;
      }
      suggestions.add(value);
      if (suggestions.length >= 10) {
        break;
      }
    }
    return suggestions;
  }

  Future<SearchResults> search({
    required String keyword,
    required int page,
  }) async {
    final data = _searchPayload(
      await client.get('/x/web-interface/search/type', {
        'search_type': 'video',
        'keyword': keyword,
        'page': '$page',
      }),
      formatMessage: '搜索结果格式错误',
      requireNumPages: true,
    );
    final raw = asJsonList(data['result']), candidates = <PopularVideo>[];
    for (final rawItem in raw) {
      final item = asJsonMap(rawItem), bvid = _string(item['bvid']);
      if (item['type'] != 'video' || bvid.isEmpty || item['title'] is! String) {
        continue;
      }
      candidates.add(
        PopularVideo(
          bvid: bvid,
          title: _plainTitle(item['title'] as String),
          cover: httpsUrl(_string(item['pic'])),
          author: _string(item['author']),
          authorId: item['mid'] is int ? item['mid'] as int : null,
          views: _int(item['play']),
          publishedAt: _int(item['pubdate']),
          durationSeconds: PopularVideo.parseDurationSeconds(item['duration']),
          description: _string(item['description']),
          isPaid: PopularVideo.paidFromJson(item),
          episodeCount: PopularVideo.episodeCountFromJson(item),
        ),
      );
    }
    final videos = candidates.where((video) => video.isPaid != true).toList();
    return SearchResults(
      videos: videos,
      hasMore: raw.isNotEmpty && page < (data['numPages'] as int),
    );
  }
}

Map<String, dynamic> _searchPayload(
  Object? data, {
  required String formatMessage,
  bool requireNumPages = false,
}) {
  if (data is Map && data.containsKey('v_voucher')) {
    throw const BilibiliException('搜索需要安全验证', requiresVerification: true);
  }
  final map = asJsonMap(data);
  if (data is! Map ||
      map['result'] is! List ||
      (requireNumPages && map['numPages'] is! int)) {
    throw FormatException(formatMessage);
  }
  return map;
}

String _string(Object? value) => value is String ? value : '';
int _int(Object? value) => value is int ? value : 0;

final _htmlTagPattern = RegExp(r'<[^>]*>');
final _htmlEntityPattern = RegExp(
  r'&(#x[0-9a-fA-F]+|#\d+|amp|lt|gt|quot|apos|nbsp);',
);
const _namedHtmlEntities = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  'nbsp': ' ',
};

String _plainTitle(String title) => title
    .replaceAll(_htmlTagPattern, '')
    .replaceAllMapped(_htmlEntityPattern, (match) {
      final entity = match[1]!, named = _namedHtmlEntities[entity];
      if (named != null) {
        return named;
      }
      final number = entity.startsWith('#x')
          ? int.tryParse(entity.substring(2), radix: 16)
          : int.tryParse(entity.substring(1));
      if (number == null ||
          number > 0x10ffff ||
          (number >= 0xd800 && number <= 0xdfff)) {
        return match[0]!;
      }
      return String.fromCharCode(number);
    });
