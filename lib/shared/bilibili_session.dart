part of 'bilibili_client.dart';

// 提供 BilibiliClient 的私有支撑：响应缓存、匿名会话、WBI 签名密钥与设备指纹参数。

// 合并同时发出的相同请求，并短时缓存对实时性要求不高的公开元数据。
class _BilibiliResponseCache {
  _BilibiliResponseCache({required this.maxEntries});
  final int maxEntries;
  final _entries =
      <String, ({DateTime expiresAt, Map<String, dynamic> json})>{};
  final _inFlight = <String, Future<Map<String, dynamic>>>{};
  Map<String, dynamic>? get(String key, DateTime now) {
    final e = _entries[key];
    if (e == null) return null;
    if (e.expiresAt.isAfter(now)) return e.json;
    _entries.remove(key);
    return null;
  }

  // 合并同时发出的相同请求，避免重复网络调用。
  Future<Map<String, dynamic>> fetchOnce(
    String key,
    Future<Map<String, dynamic>> Function() loader,
  ) {
    final running = _inFlight[key];
    if (running != null) return running;
    late final Future<Map<String, dynamic>> future;
    future = loader().whenComplete(() {
      if (identical(_inFlight[key], future)) _inFlight.remove(key);
    });
    return _inFlight[key] = future;
  }

  void put(
    String key,
    Map<String, dynamic> json,
    DateTime expiresAt,
    DateTime now,
  ) {
    // 写入时顺带清理已过期条目，避免过期响应长期占用缓存名额。
    _entries.removeWhere((_, e) => !e.expiresAt.isAfter(now));
    _entries.remove(key);
    if (_entries.length >= maxEntries) _entries.remove(_entries.keys.first);
    _entries[key] = (expiresAt: expiresAt, json: json);
  }

  // 主动清理缓存；[clearAll] 为 true 时直接清空，否则仅移除已过期条目。
  void trim(DateTime now, {bool clearAll = false}) {
    if (clearAll) {
      _entries.clear();
      return;
    }
    _entries.removeWhere((_, e) => !e.expiresAt.isAfter(now));
  }
}

// 维护匿名会话 Cookie：申请设备指纹与可选 web ticket。
class _AnonymousSession {
  static const _ticketPath =
      '/bapis/bilibili.api.ticket.v1.Ticket/GenWebTicket';
  String? _cookie;
  DateTime? _expires;
  Future<String>? _loading;
  int _generation = 0;
  Future<String> get() {
    if (_cookie != null && DateTime.now().isBefore(_expires!)) {
      return Future.value(_cookie);
    }
    if (_loading != null) return _loading!;
    late final Future<String> future;
    future = _load(_generation).whenComplete(() {
      if (identical(_loading, future)) _loading = null;
    });
    return _loading = future;
  }

  // 使缓存中的匿名 Cookie 失效，并阻止仍在进行的旧初始化写回。
  void invalidate() {
    _generation++;
    _cookie = null;
    _expires = null;
    _loading = null;
  }

  static Never _throwRisk() =>
      throw const BilibiliException('请求触发安全风控', code: -352);
  // 申请可选的 web ticket；返回 null 或抛出异常时由调用方降级为短时匿名会话。
  Future<({String ticket, int expires})?> _fetchTicket(
    String cookie,
    DateTime now,
  ) async {
    final seconds = now.millisecondsSinceEpoch ~/ 1000;
    // Public web-ticket protocol key, not an account credential.
    final signature = Hmac(
      sha256,
      utf8.encode('XgwSnGZ1p'),
    ).convert(utf8.encode('ts$seconds')).toString();
    final ticket = await BilibiliClient._requestJson(
      Uri.https('api.bilibili.com', _ticketPath, {
        'key_id': 'ec02',
        'hexsign': signature,
        'context[ts]': '$seconds',
        'csrf': '',
      }),
      cookie,
      true,
    );
    if (ticket['code'] == -352) _throwRisk();
    final data = ticket['data'];
    if (ticket['code'] != 0 ||
        data is! Map ||
        data['ticket'] is! String ||
        data['created_at'] is! int ||
        data['ttl'] is! int) {
      return null;
    }
    final created = data['created_at'] as int,
        ttl = data['ttl'] as int,
        expires = created + ttl;
    if (created <= 0 ||
        ttl <= 0 ||
        !DateTime.fromMillisecondsSinceEpoch(expires * 1000).isAfter(now)) {
      return null;
    }
    return (ticket: data['ticket'] as String, expires: expires);
  }

  Future<String> _load(int generation) async {
    try {
      final json = await BilibiliClient._requestJson(
        Uri.https('api.bilibili.com', '/x/frontend/finger/spi'),
      );
      if (json['code'] == -352) _throwRisk();
      final data = json['data'];
      if (json['code'] != 0 ||
          data is! Map ||
          data['b_3'] is! String ||
          data['b_4'] is! String) {
        throw const FormatException('匿名会话初始化失败');
      }
      final now = DateTime.now(),
          random = Random.secure(),
          id = _randomHex(random, 32).toUpperCase();
      final stamp = now.millisecondsSinceEpoch,
          tail = (stamp % 100000).toString().padLeft(5, '0');
      final uuid =
          '${id.substring(0, 8)}-${id.substring(8, 12)}-${id.substring(12, 16)}-${id.substring(16, 20)}-${id.substring(20)}${tail}infoc';
      final cookies = <String, String>{
        'buvid3': data['b_3'] as String,
        'buvid4': data['b_4'] as String,
        'b_nut': '${stamp ~/ 1000}',
        'b_lsid':
            '${_randomHex(random, 64).toUpperCase()}_${stamp.toRadixString(16).toUpperCase()}',
        '_uuid': uuid,
      };
      String cookieHeader() =>
          cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
      var expires = now.add(const Duration(minutes: 5));
      try {
        final ticket = await _fetchTicket(cookieHeader(), now);
        if (ticket != null) {
          cookies['bili_ticket'] = ticket.ticket;
          cookies['bili_ticket_expires'] = '${ticket.expires}';
          expires = DateTime.fromMillisecondsSinceEpoch(ticket.expires * 1000);
        }
      } catch (error) {
        if (error is BilibiliException && error.isRiskControl) rethrow;
        // A ticket is optional for public requests; retry it on a later session.
      }
      // PipePipe adds the browser fingerprint after requesting the web ticket.
      cookies['buvid_fp'] = _randomHex(random, 32);
      final cookie = cookieHeader();
      if (generation == _generation) {
        _cookie = cookie;
        _expires = expires;
      }
      return cookie;
    } catch (error) {
      if (error is BilibiliException && error.isRiskControl) rethrow;
      // An unavailable fingerprint endpoint should not prevent public requests.
    }
    if (generation == _generation) {
      _cookie = '';
      _expires = DateTime.now().add(const Duration(minutes: 5));
    }
    return '';
  }
}

String _randomHex(Random random, int length) =>
    List.generate(length, (_) => random.nextInt(16).toRadixString(16)).join();

// 获取并缓存 WBI 签名密钥，按上海时间次日零点过期。
class _WbiKeys {
  static const _indexOrder =
      '46,47,18,2,53,8,23,32,15,50,10,31,58,3,45,35,27,43,5,49,33,9,42,19,29,28,14,39,12,38,41,13,37,48,7,16,24,55,40,61,'
      '26,17,0,1,60,51,30,4,22,25,54,21,56,59,6,63,57,62,11,36,20,34,44,52';
  static final _indices = _indexOrder.split(',').map(int.parse).toList();
  String? _key;
  DateTime? _expires;
  Future<String>? _loading;
  Future<String> get(BilibiliClient client) {
    if (_key != null && DateTime.now().isBefore(_expires!)) {
      return Future.value(_key);
    }
    return _loading ??= _load(client).whenComplete(() => _loading = null);
  }

  Future<String> _load(BilibiliClient client) async {
    final data =
        await client.get('/x/web-interface/nav', {}) as Map<String, dynamic>;
    final image = data['wbi_img'] as Map<String, dynamic>;
    String key(String field) =>
        Uri.parse(image[field] as String).pathSegments.last.split('.').first;
    final raw = key('img_url') + key('sub_url');
    if (raw.length < 64) throw const FormatException('签名密钥无效');
    _key = _indices.map((i) => raw[i]).join().substring(0, 32);
    final shanghai = DateTime.now().toUtc().add(const Duration(hours: 8));
    _expires = DateTime.utc(
      shanghai.year,
      shanghai.month,
      shanghai.day + 1,
    ).subtract(const Duration(hours: 8));
    return _key!;
  }
}

class _BilibiliDevice {
  _BilibiliDevice(Random random)
    : version = 130 + random.nextInt(8),
      width = 1860 - random.nextInt(60),
      height = 990 - random.nextInt(60),
      gpu = _gpus[random.nextInt(_gpus.length)];
  static const _gpus = [
    ('Intel', 'Intel(R) UHD Graphics 630 (0x00003E92)'),
    ('Intel', 'Intel(R) Iris(R) Xe Graphics (0x000046A6)'),
    ('AMD', 'AMD Radeon RX 6600 (0x000073FF)'),
    ('NVIDIA', 'NVIDIA GeForce RTX 3060 (0x00002504)'),
  ];
  final int version, width, height;
  final (String, String) gpu;
  late final String encodedCoverImage = _encodeDeviceImage(
    'ANGLE (${gpu.$1}, ${gpu.$2} Direct3D11 vs_5_0 ps_5_0, D3D11)Google Inc. (${gpu.$1})',
  );
  String get userAgent =>
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/$version.0.0.0 Safari/537.36';
}

final _deviceRandom = Random.secure();
_BilibiliDevice _device = _BilibiliDevice(_deviceRandom);
String get bilibiliUserAgent => _device.userAgent;
void regenerateBilibiliDevice() => _device = _BilibiliDevice(_deviceRandom);
String _encodeDeviceImage(String value) {
  final result = base64.encode(utf8.encode(value));
  return result.substring(0, result.length - 2);
}

final _encodedWebGlImage = _encodeDeviceImage(
  'WebGL 1.0 (OpenGL ES 2.0 Chromium)',
);

// The space API expects the same family of parameters as the web player.
Map<String, String> webDeviceParameters() {
  final wh = _deviceRandom.nextInt(114),
      of = _deviceRandom.nextInt(514),
      width = _device.width,
      height = _device.height;
  return {
    'dm_img_list': '[]',
    'dm_img_str': _encodedWebGlImage,
    'dm_cover_img_str': _device.encodedCoverImage,
    'dm_img_inter': jsonEncode({
      'ds': [],
      'wh': [2 * width + 2 * height + 3 * wh, 4 * width - height + wh, wh],
      'of': [of, 2 * of, of],
    }),
  };
}
