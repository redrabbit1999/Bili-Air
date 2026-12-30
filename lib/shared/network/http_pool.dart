import 'dart:io';

import 'package:dio/dio.dart';
import 'package:dio/io.dart';

// 应用级共享 HttpClient 连接池与 Dio 实例。
class HttpPool {
  HttpPool._();

  static const _timeout = Duration(seconds: 15);

  // 保留给仍直接使用 dart:io 的调用方，并与 Dio 共用同一连接池。
  static final HttpClient shared = HttpClient()
    ..connectionTimeout = _timeout
    ..idleTimeout = _timeout;

  static final Dio dio = Dio(
    BaseOptions(
      connectTimeout: _timeout,
      receiveTimeout: _timeout,
      sendTimeout: _timeout,
    ),
  )..httpClientAdapter = IOHttpClientAdapter(createHttpClient: () => shared);
}
