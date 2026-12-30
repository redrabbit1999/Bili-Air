import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../errors/app_error.dart';
import '../errors/bilibili_exception.dart';
import 'background_json.dart';
import 'cache/memory_cache_registry.dart';
import 'network/http_pool.dart';

export '../errors/bilibili_exception.dart';

part 'bilibili_session.dart';

// 封装 Bilibili 接口请求与校验、WBI 签名、BV/AV 转换、匿名会话、响应缓存及设备指纹。
typedef BilibiliRequest = Future<Map<String, dynamic>> Function(Uri uri);

// B 站播放接口和客户端投稿分页都使用 AV 编号。
int? bilibiliAidFromBvid(String bvid) {
  const alphabet = 'FcwAPNKTMug3GV5Lj7EJnHpWsx4tb8haYeviqBz6rkCy12mUSDQX9RdoZf';
  if (bvid.length != 12 || !bvid.startsWith('BV')) return null;
  final c = bvid.split(''), a = c[3], b = c[4];
  c[3] = c[9];
  c[9] = a;
  c[4] = c[7];
  c[7] = b;
  var value = 0;
  for (final char in c.skip(3)) {
    final digit = alphabet.indexOf(char);
    if (digit < 0) return null;
    value = value * 58 + digit;
  }
  return (value & 2251799813685247) ^ 23442827791579;
}

class BilibiliClient {
  const BilibiliClient({this.request});
  final BilibiliRequest? request;
  static final _defaultKeys = _WbiKeys(),
      _testKeys = Expando<_WbiKeys>(),
      _session = _AnonymousSession();
  static final _responseCache = _BilibiliResponseCache(maxEntries: 32);
  static final _signStrip = RegExp(r"[!'()*]"),
      _paidPattern = RegExp('充电专属|付费专属|付费观看');
  static const _spacePaths = {
    '/x/web-interface/card',
    '/x/space/wbi/arc/search',
    '/x/series/recArchivesByKeywords',
    '/x/v2/space/archive/cursor',
  };
  static const _paidPaths = {
    '/x/player/wbi/playurl',
    '/x/web-interface/wbi/view',
  };
  static const _operations = {
    '/x/player/wbi/playurl': '获取播放地址',
    '/x/web-interface/wbi/view': '获取视频信息',
    '/x/space/wbi/arc/search': '获取作者投稿',
    '/x/web-interface/search/type': '搜索视频',
    '/x/series/recArchivesByKeywords': '获取备用投稿',
    '/x/web-interface/nav': '获取签名信息',
  };
  static Duration? _cacheTtl(String path) => switch (path) {
    '/x/web-interface/archive/related' => const Duration(minutes: 2),
    '/x/web-interface/card' => const Duration(minutes: 5),
    '/x/web-interface/wbi/view' => const Duration(seconds: 30),
    _ => null,
  };
  // 丢弃当前匿名身份，后续请求会重新申请 Cookie。
  static void resetAnonymousSession() => _session.invalidate();
  // 清理接口响应缓存；[clearAll] 为 true 时清空全部条目，用于系统内存压力回收。
  static void trimCache({bool clearAll = false}) =>
      _responseCache.trim(DateTime.now(), clearAll: clearAll);
  static Never _throwBlockedResponse() =>
      throw const BilibiliException('请求被安全验证拦截', statusCode: 412);
  static bool _isHtmlDocument(String body) {
    final head = (body.length > 256 ? body.substring(0, 256) : body)
        .trimLeft()
        .toLowerCase();
    return head.startsWith('<!doctype html') || head.startsWith('<html');
  }

  // 统一将接口级错误转换为充电专属异常或 BilibiliException。
  static Never _throwApiError(
    Map<String, dynamic> json, {
    bool checkPaid = false,
  }) {
    final message = json['message'], code = json['code'];
    if (checkPaid && message is String && _paidPattern.hasMatch(message)) {
      throw const PaidVideoException();
    }
    throw BilibiliException(
      message as String? ?? '接口返回错误',
      code: code is int ? code : null,
    );
  }

  static Future<Response<T>> _send<T>(
    String method,
    Uri uri, {
    required Map<String, dynamic> headers,
    required ResponseType responseType,
  }) async {
    MemoryCacheRegistry.registerOnce(
      'bilibili_client_response_cache',
      trimCache,
    );
    try {
      return await HttpPool.dio.requestUri<T>(
        uri,
        options: Options(
          method: method,
          headers: headers,
          responseType: responseType,
          receiveDataWhenStatusError: false,
        ),
      );
    } on DioException catch (error) {
      // 保留非 2xx 立即抛出 BilibiliException 的原有语义，不读取错误响应体。
      if (error.type == DioExceptionType.badResponse) {
        throw BilibiliException('请求失败', statusCode: error.response?.statusCode);
      }
      rethrow;
    }
  }

  static Map<String, dynamic> _browserHeaders(Uri uri, [String? cookie]) => {
    HttpHeaders.userAgentHeader: bilibiliUserAgent,
    HttpHeaders.refererHeader: _spacePaths.contains(uri.path)
        ? 'https://space.bilibili.com/'
        : 'https://www.bilibili.com/',
    HttpHeaders.acceptLanguageHeader: 'zh-CN,zh;q=0.9',
    if (cookie != null && cookie.isNotEmpty) HttpHeaders.cookieHeader: cookie,
  };
  // 统一记录失败操作并透传异常；不记录 URI、参数、响应消息或 Cookie。
  static Future<T> _guard<T>(
    String operation,
    Future<T> Function() body,
  ) async {
    try {
      return await body();
    } catch (error) {
      AppError.from(error).log(operation);
      rethrow;
    }
  }

  Future<Map<String, dynamic>> _sendJson(Uri uri, bool useSession) async {
    if (request != null) return request!(uri);
    // PipePipe 的视频详情请求不携带会话 Cookie，也不等待匿名会话初始化。
    return _requestJson(
      uri,
      useSession && uri.path != '/x/web-interface/wbi/view'
          ? await _session.get()
          : null,
    );
  }

  // 默认携带匿名会话；[useSession] 为 false 时请求完全不带 Cookie。
  Future<dynamic> get(
    String path,
    Map<String, String> query, {
    String host = 'api.bilibili.com',
    bool useSession = true,
  }) => _guard(_operations[path] ?? '接口请求', () async {
    final uri = _buildUri(host, path, query),
        cacheKey = uri.toString(),
        ttl = request == null ? _cacheTtl(path) : null;
    final cached = ttl == null
        ? null
        : _responseCache.get(cacheKey, DateTime.now());
    final json =
        cached ??
        await (ttl == null
            ? _sendJson(uri, useSession)
            : _responseCache.fetchOnce(
                cacheKey,
                () => _sendJson(uri, useSession),
              ));
    final code = json['code'],
        navKeys =
            path == '/x/web-interface/nav' &&
            code == -101 &&
            json['data'] is Map &&
            (json['data'] as Map)['wbi_img'] != null;
    if (code != 0 && !navKeys) {
      _throwApiError(json, checkPaid: _paidPaths.contains(path));
    }
    if (ttl != null && cached == null) {
      final now = DateTime.now();
      _responseCache.put(cacheKey, json, now.add(ttl), now);
    }
    return json['data'];
  });
  static String _encodeQueryValue(String input) =>
      Uri.encodeQueryComponent(input).replaceAll('+', '%20');
  // 构建接口 URI，查询值中的空格统一编码为 %20 而非 +。
  static Uri _buildUri(String host, String path, Map<String, String> query) {
    final base = Uri.https(host, path);
    if (query.isEmpty) return base;
    return base.replace(
      query: query.entries
          .map(
            (e) =>
                '${Uri.encodeQueryComponent(e.key)}=${_encodeQueryValue(e.value)}',
          )
          .join('&'),
    );
  }

  // 请求接口并返回完整 JSON 响应，不剥离 data，不启用响应缓存。
  Future<Map<String, dynamic>> getRaw(
    String path,
    Map<String, String> query, {
    String host = 'api.bilibili.com',
    bool useSession = true,
  }) => _guard(path == '/main/suggest' ? '获取搜索建议' : '原始接口请求', () async {
    final json = await _sendJson(_buildUri(host, path, query), useSession);
    if (json['code'] != 0) _throwApiError(json);
    return json;
  });
  Future<Map<String, String>> sign(Map<String, String> params) async {
    final keys = request == null
        ? _defaultKeys
        : (_testKeys[request!] ??= _WbiKeys());
    final mixin = await keys.get(this);
    final values = <String, String>{
      ...params,
      'wts': '${DateTime.now().millisecondsSinceEpoch ~/ 1000}',
    };
    final query = (values.keys.toList()..sort())
        .map((key) {
          final value = values[key] = values[key]!.replaceAll(_signStrip, '');
          return '${_encodeQueryValue(key)}=${_encodeQueryValue(value)}';
        })
        .join('&');
    values['w_rid'] = md5.convert(utf8.encode(query + mixin)).toString();
    return values;
  }

  static Future<Map<String, dynamic>> _requestJson(
    Uri uri, [
    String? cookie,
    bool post = false,
  ]) async {
    // PipePipe 的视频详情请求显式清空 Cookie，并使用下载器默认 UA。
    final headers = uri.path == '/x/web-interface/wbi/view'
        ? <String, dynamic>{
            HttpHeaders.userAgentHeader: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:128.0) Gecko/20100101 Firefox/128.0',
            HttpHeaders.cookieHeader: '',
          }
        : _browserHeaders(uri, cookie);
    final response = await _send<String>(
      post ? 'POST' : 'GET',
      uri,
      headers: headers,
      responseType: ResponseType.plain,
    );
    final body = response.data ?? '';
    if (_isHtmlDocument(body)) _throwBlockedResponse();
    // 大响应放到后台 Isolate 解码，避免阻塞 UI 主线程；小响应留在主线程省去通信开销。
    final json = await decodeJsonInBackground(body);
    if (json is! Map<String, dynamic>) throw const FormatException('接口响应格式错误');
    return json;
  }
}
