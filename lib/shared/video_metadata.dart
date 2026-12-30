// 格式化视频列表和详情页共用的播放量与发布时间。

String _twoDigits(int value) => value.toString().padLeft(2, '0');
String formatVideoViews(int views) =>
    views >= 10000 ? '${(views / 10000).toStringAsFixed(1)}万' : '$views';
String formatCountCn(int count) {
  if (count >= 100000000) return '${(count / 100000000).toStringAsFixed(1)}亿';
  if (count >= 10000) return '${(count / 10000).toStringAsFixed(1)}万';
  return '$count';
}

String? formatVideoPublishedAt(int publishedAt) {
  if (publishedAt <= 0) return null;
  final time = DateTime.fromMillisecondsSinceEpoch(publishedAt * 1000);
  final date =
      '${time.year.toString().padLeft(4, '0')}-'
      '${_twoDigits(time.month)}-${_twoDigits(time.day)}';
  return '$date ${_twoDigits(time.hour)}:${_twoDigits(time.minute)}';
}

String formatClockDuration(int totalSeconds) {
  final safeSeconds = totalSeconds < 0 ? 0 : totalSeconds;
  final hours = safeSeconds ~/ 3600;
  final minutes = _twoDigits(safeSeconds ~/ 60 % 60);
  final seconds = _twoDigits(safeSeconds % 60);
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}

String formatVideoRelativeTime(int publishedAt) {
  if (publishedAt <= 0) return '时间未知';
  final seconds = DateTime.now().millisecondsSinceEpoch ~/ 1000 - publishedAt;
  if (seconds < 60) return '刚刚';
  if (seconds < 3600) return '${seconds ~/ 60}分钟前';
  if (seconds < 86400) return '${seconds ~/ 3600}小时前';
  final days = seconds ~/ 86400;
  if (days < 30) return '$days天前';
  if (days < 365) return '${days ~/ 30}个月前';
  return '${days ~/ 365}年前';
}
