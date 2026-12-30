import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:dio/dio.dart';

import '../../../errors/app_error.dart';
import '../../../shared/bilibili_client.dart';
import '../../../shared/cache/memory_cache_registry.dart';
import '../../../shared/network/http_pool.dart';

// 只读 B 站 XML 弹幕服务：在后台 Isolate 解压解析弹幕并按时间窗口分桶，供播放器按播放进度取用。

// 单条弹幕：出现时间与文本。
class DanmakuItem {
  const DanmakuItem({required this.time, required this.text});

  final Duration time;
  final String text;
}

// 非空时间窗口桶：[start, end) 区间内的弹幕列表。
class DanmakuBucket {
  const DanmakuBucket({
    required this.start,
    required this.end,
    required this.items,
  });

  final Duration start;
  final Duration end;
  final List<DanmakuItem> items;
}

// 按对齐窗口 [k * window, (k + 1) * window) 分桶，跳过空桶。
List<DanmakuBucket> groupDanmakuByWindow(
  List<DanmakuItem> items, {
  Duration window = const Duration(seconds: 5),
}) {
  final windowMicros = window.inMicroseconds;
  if (windowMicros <= 0) {
    throw ArgumentError.value(window, 'window', '窗口时长必须大于 0');
  }
  if (items.isEmpty) return const [];

  final sorted = List<DanmakuItem>.of(items);
  var isSorted = true;
  for (var i = 1; i < sorted.length; i++) {
    if (sorted[i - 1].time > sorted[i].time) {
      isSorted = false;
      break;
    }
  }
  if (!isSorted) sorted.sort((a, b) => a.time.compareTo(b.time));

  final buckets = <DanmakuBucket>[];
  int? currentK;
  var currentItems = <DanmakuItem>[];
  void flush() {
    final k = currentK;
    if (k == null) return;
    final start = Duration(microseconds: k * windowMicros);
    buckets.add(
      DanmakuBucket(
        start: start,
        end: Duration(microseconds: (k + 1) * windowMicros),
        items: List<DanmakuItem>.unmodifiable(currentItems),
      ),
    );
  }

  for (final item in sorted) {
    final micros = item.time.inMicroseconds;
    final k = (micros < 0 ? 0 : micros) ~/ windowMicros;
    if (k != currentK) {
      flush();
      currentK = k;
      currentItems = <DanmakuItem>[];
    }
    currentItems.add(item);
  }
  flush();
  return List<DanmakuBucket>.unmodifiable(buckets);
}

// 弹幕服务基类，便于测试或替换数据来源。
class DanmakuService {
  const DanmakuService();

  Future<List<DanmakuItem>> fetchDanmaku(int cid) => throw UnimplementedError();
}

// B 站弹幕实现：LRU 缓存最近 8 个 cid，后台解压解析 XML 弹幕。
class BilibiliDanmakuService extends DanmakuService {
  const BilibiliDanmakuService();

  static const _maxCacheEntries = 8;
  static const _cacheToken = 'bilibili_danmaku_service_cache';
  static final Map<int, List<DanmakuItem>> _cache = <int, List<DanmakuItem>>{};

  static void _trimCache() => _cache.clear();

  static List<DanmakuItem>? _readCache(int cid) {
    final cached = _cache.remove(cid);
    if (cached == null) return null;
    _cache[cid] = cached;
    return cached;
  }

  static void _writeCache(int cid, List<DanmakuItem> items) {
    _cache.remove(cid);
    _cache[cid] = items;
    while (_cache.length > _maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  @override
  Future<List<DanmakuItem>> fetchDanmaku(int cid) async {
    MemoryCacheRegistry.registerOnce(
      _cacheToken,
      ({bool clearAll = false}) => _trimCache(),
    );
    final cached = _readCache(cid);
    if (cached != null) return cached;

    try {
      final response = await HttpPool.dio.getUri<List<int>>(
        Uri.parse('https://api.bilibili.com/x/v1/dm/list.so?oid=$cid'),
        options: Options(
          responseType: ResponseType.bytes,
          headers: {
            'User-Agent': bilibiliUserAgent,
            'Referer': 'https://www.bilibili.com/',
          },
          receiveDataWhenStatusError: false,
        ),
      );
      final data = response.data;
      if (data == null || data.isEmpty) {
        const empty = <DanmakuItem>[];
        _writeCache(cid, empty);
        return empty;
      }
      final items = await Isolate.run(() => _decodeAndParseDanmaku(data));
      final result = List<DanmakuItem>.unmodifiable(items);
      _writeCache(cid, result);
      return result;
    } catch (error) {
      AppError.from(error).log('获取弹幕');
      rethrow;
    }
  }
}

// 全局共享的 B 站弹幕服务实例。
const bilibiliDanmakuService = BilibiliDanmakuService();

// 在后台 Isolate 中解压并解析弹幕 XML，跳过无效条目并按时间升序返回。
List<DanmakuItem> _decodeAndParseDanmaku(List<int> bytes) {
  final xml = _decodeDanmakuBytes(bytes);
  final pattern = RegExp(r'<d p="([^"]*)">([\s\S]*?)</d>');
  final items = <DanmakuItem>[];

  for (final match in pattern.allMatches(xml)) {
    final parts = match.group(1)!.split(',');
    if (parts.isEmpty) continue;
    final seconds = double.tryParse(parts[0].trim());
    if (seconds == null || !seconds.isFinite || seconds < 0) continue;

    final text = _unescapeXmlEntities(match.group(2)!).trim();
    if (text.isEmpty) continue;

    items.add(
      DanmakuItem(
        time: Duration(milliseconds: (seconds * 1000).round()),
        text: text,
      ),
    );
  }

  items.sort((a, b) => a.time.compareTo(b.time));
  return items;
}

// 尝试 raw zlib、标准 zlib，最后回退为原始 UTF-8 文本。
String _decodeDanmakuBytes(List<int> bytes) {
  try {
    return utf8.decode(ZLibCodec(raw: true).decode(bytes));
  } on Exception {
    try {
      return utf8.decode(ZLibCodec(raw: false).decode(bytes));
    } on Exception {
      return utf8.decode(bytes, allowMalformed: true);
    }
  }
}

// 还原 XML/HTML 实体与十进制、十六进制数字字符引用。
String _unescapeXmlEntities(String text) {
  if (!text.contains('&')) return text;
  final pattern = RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|amp|lt|gt|quot|apos);');
  return text.replaceAllMapped(pattern, (match) {
    final entity = match.group(1)!;
    switch (entity) {
      case 'amp':
        return '&';
      case 'lt':
        return '<';
      case 'gt':
        return '>';
      case 'quot':
        return '"';
      case 'apos':
        return "'";
    }
    final int? code;
    if (entity.startsWith('#x')) {
      code = int.tryParse(entity.substring(2), radix: 16);
    } else {
      code = int.tryParse(entity.substring(1));
    }
    if (code == null ||
        code <= 0 ||
        code > 0x10FFFF ||
        (code >= 0xD800 && code <= 0xDFFF)) {
      return match.group(0)!;
    }
    return String.fromCharCode(code);
  });
}
