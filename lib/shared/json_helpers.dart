// 提供 JSON 值安全转换与网络地址规范化的通用辅助函数。

Map<String, dynamic> asJsonMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return const {};
}

List<dynamic> asJsonList(Object? value) => value is List ? value : const [];

int? asJsonInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

String normalizeHttpUrl(String? raw) {
  final trimmed = raw?.trim() ?? '';
  if (trimmed.isEmpty) return '';
  if (trimmed.startsWith('//')) return 'https:$trimmed';
  return trimmed;
}

String httpsUrl(String url) =>
    normalizeHttpUrl(url).replaceFirst('http://', 'https://');
