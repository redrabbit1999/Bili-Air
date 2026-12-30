import 'dart:convert';
import 'dart:isolate';

// 大体积 JSON 编解码放入后台 Isolate，避免阻塞 UI 主线程。
const int backgroundJsonThreshold = 64 * 1024;

Future<Object?> decodeJsonInBackground(
  String source, {
  int threshold = backgroundJsonThreshold,
}) async {
  if (source.length > threshold) {
    return Isolate.run(() => jsonDecode(source));
  }
  return jsonDecode(source);
}

Future<String> encodeJsonInBackground(Object? value) =>
    Isolate.run(() => jsonEncode(value));
