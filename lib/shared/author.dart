// 定义作者信息模型及其 JSON 转换（含可选粉丝数与投稿数）。

class Author {
  const Author({
    required this.id,
    required this.name,
    this.avatar = '',
    this.fans,
    this.videoCount,
  });
  final int id;
  final String name, avatar;
  // 粉丝数与投稿数来自作者资料卡，搜索结果和评论等入口可能暂时拿不到。
  final int? fans, videoCount;
  factory Author.fromJson(Map<String, dynamic> json) {
    final fans = json['fans'], count = json['videoCount'];
    return Author(
      id: json['id'] as int,
      name: json['name'] as String,
      avatar: json['avatar'] as String? ?? '',
      fans: fans is num ? fans.toInt() : null,
      videoCount: count is num && count >= 0 ? count.toInt() : null,
    );
  }
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'avatar': avatar,
    if (fans != null) 'fans': fans,
    if (videoCount != null) 'videoCount': videoCount,
  };
}
