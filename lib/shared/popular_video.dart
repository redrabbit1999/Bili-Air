import 'json_helpers.dart';

// 定义视频列表模型及其 JSON 转换、付费标识与总集数（多 P 集数字段）解析。

class PopularVideo {
  const PopularVideo({
    required this.bvid,
    required this.title,
    required this.cover,
    required this.author,
    required this.views,
    this.cid,
    this.description = '',
    this.authorId,
    this.authorAvatar = '',
    this.publishedAt = 0,
    this.durationSeconds,
    this.isPaid,
    this.episodeCount,
  });
  final String bvid, title, cover, author, description, authorAvatar;
  final int views, publishedAt;
  final int? cid, authorId, durationSeconds, episodeCount;
  final bool? isPaid; // null 表示列表未提供付费标识。
  static int? parseDurationSeconds(Object? value) {
    if (value is int) return value >= 0 ? value : null;
    if (value is! String) return null;
    final parts = value.split(':');
    if (parts.length < 2 || parts.length > 3) return null;
    var seconds = 0;
    for (final part in parts) {
      final number = int.tryParse(part);
      if (number == null || number < 0) return null;
      seconds = seconds * 60 + number;
    }
    return seconds;
  }

  // 解析文本中的首个正整数（如“10集”“更新至24集”），无效或 <=0 返回 null。
  static int? parseEpisodeCountText(Object? value) {
    if (value is! String) return null;
    final match = RegExp(r'-?\d+').firstMatch(value);
    final count = match == null ? null : int.tryParse(match.group(0)!);
    return count != null && count > 0 ? count : null;
  }

  static int? episodeCountFromJson(Map<String, dynamic> json) {
    for (final key in const ['episodeCount', 'videos', 'episodes_count']) {
      final count = asJsonInt(json[key]);
      if (count != null && count > 0) return count;
    }
    final pages = json['pages'];
    if (pages is List && pages.isNotEmpty) return pages.length;
    return parseEpisodeCountText(
      json['episode_count_text'] ?? json['episodes_info'],
    );
  }

  static bool? paidFromJson(Map<String, dynamic> json) {
    final rights = json['rights'];
    final flags = [
      if (rights is Map) ...[
        rights['pay'],
        rights['ugc_pay'],
        rights['arc_pay'],
        rights['ugc_pay_preview'],
      ],
      json['ugc_pay'],
      json['is_pay'],
      json['is_ugcpay'],
      json['elec_arc_type'],
      json['is_charging_arc'],
      json['is_upower_exclusive'],
      json['is_upower_play'],
      json['badgepay'],
      json['is_charge_video'],
      json['is_chargeable_season'],
      json['has_charging_pay'],
      json['isPaid'],
    ].map(_paidFlagState);
    final states = [...flags, _chargingPayState(json['charging_pay'])];
    final badges = [json['badge'], json['badges'], json['elec_arc_badge']];
    if (badges.any(_hasPaidBadge) || states.contains(true)) return true;
    return states.contains(false) ? false : null;
  }

  // 解析布尔、数字或字符串形式的付费标记；无法判断时返回 null。
  static bool? _paidFlagState(Object? value) {
    if (value is String) {
      final text = value.trim().toLowerCase();
      if (text == 'true') return true;
      if (text == 'false') return false;
      value = int.tryParse(text);
    }
    if (value is bool) return value;
    if (value is num) {
      return value > 0
          ? true
          : value == 0
          ? false
          : null;
    }
    return null;
  }

  // charging_pay 通常是含充电档位的对象，如 {"level": 20}；true 优先于 false。
  static bool? _chargingPayState(Object? value) {
    if (value is! Map) return _paidFlagState(value);
    final states = value.values.map(_paidFlagState);
    if (states.contains(true)) return true;
    return states.contains(false) ? false : null;
  }

  static bool _hasPaidBadge(Object? value) {
    if (value is String) return ['充电专属', '充电专享', '付费专属'].any(value.contains);
    if (value is Map) return _hasPaidBadge(value['text']);
    return value is List && value.any(_hasPaidBadge);
  }

  Map<String, dynamic> toJson() => {
    'bvid': bvid,
    'title': title,
    'pic': cover,
    'owner': {'name': author, 'mid': authorId, 'face': authorAvatar},
    'stat': {'view': views},
    'cid': cid,
    'desc': description,
    'pubdate': publishedAt,
    if (durationSeconds != null) 'duration': durationSeconds,
    if (isPaid != null) 'isPaid': isPaid,
    if (episodeCount != null) 'episodeCount': episodeCount,
  };
  factory PopularVideo.fromJson(Map<String, dynamic> json) {
    final owner = asJsonMap(json['owner']), stat = asJsonMap(json['stat']);
    return PopularVideo(
      bvid: json['bvid'] as String,
      title: json['title'] as String,
      cover: httpsUrl(json['pic'] as String),
      author: owner['name'] as String,
      authorId: owner['mid'] as int?,
      authorAvatar: httpsUrl(owner['face'] as String? ?? ''),
      views: stat['view'] as int,
      cid: json['cid'] as int?,
      description: json['desc'] as String? ?? '',
      publishedAt: json['pubdate'] as int? ?? 0,
      durationSeconds: parseDurationSeconds(json['duration']),
      isPaid: paidFromJson(json),
      episodeCount: episodeCountFromJson(json),
    );
  }
}
