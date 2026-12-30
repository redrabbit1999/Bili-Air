import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'bilibili_exception.dart';

// 将网络、接口和播放等异常归类为统一的应用错误。

enum AppErrorKind {
  riskControl,
  timeout,
  network,
  api,
  paid,
  playback,
  format,
  unknown,
}

class AppError {
  const AppError(this.kind, {this.apiCode, this.statusCode, this.errorType});

  final AppErrorKind kind;
  final int? apiCode, statusCode;
  final String? errorType;

  factory AppError.from(Object? error, {bool playback = false}) =>
      switch (error) {
        PaidVideoException() => const AppError(AppErrorKind.paid),
        BilibiliException(
          :final isRiskControl,
          :final code,
          :final statusCode,
        ) =>
          AppError(
            isRiskControl ? AppErrorKind.riskControl : AppErrorKind.api,
            apiCode: code,
            statusCode: statusCode,
          ),
        TimeoutException() => const AppError(AppErrorKind.timeout),
        FormatException() => const AppError(AppErrorKind.format),
        DioException() => _fromDio(error, playback),
        _ when _isNetworkError(error) => const AppError(AppErrorKind.network),
        _ when playback || error is PlatformException => const AppError(
          AppErrorKind.playback,
        ),
        _ => AppError(
          AppErrorKind.unknown,
          errorType: error?.runtimeType.toString(),
        ),
      };

  static bool _isNetworkError(Object? error) =>
      error is SocketException ||
      error is HttpException ||
      error is HandshakeException ||
      error is TlsException;
  static AppError _fromDio(DioException error, bool playback) =>
      switch (error.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.transformTimeout => const AppError(
          AppErrorKind.timeout,
        ),
        DioExceptionType.badResponse => AppError(
          AppErrorKind.network,
          statusCode: error.response?.statusCode,
        ),
        DioExceptionType.connectionError ||
        DioExceptionType.badCertificate => const AppError(AppErrorKind.network),
        DioExceptionType.cancel ||
        DioExceptionType.unknown => _innerDio(error.error, playback),
      };
  static AppError _innerDio(Object? error, bool playback) {
    if (_isNetworkError(error)) {
      return const AppError(AppErrorKind.network);
    }
    if (error is TimeoutException) {
      return const AppError(AppErrorKind.timeout);
    }
    if (error is FormatException) {
      return const AppError(AppErrorKind.format);
    }
    return playback
        ? const AppError(AppErrorKind.playback)
        : AppError(
            AppErrorKind.unknown,
            errorType: error?.runtimeType.toString(),
          );
  }

  String message(String fallback) => switch (kind) {
    AppErrorKind.riskControl => '请求触发安全风控，请稍后重试',
    AppErrorKind.timeout => '请求超时，请检查网络后重试',
    AppErrorKind.network => '网络连接失败，请检查网络后重试',
    AppErrorKind.api when apiCode == -101 => '需要登录后才能访问',
    AppErrorKind.paid => '付费或充电专属视频，需要相应权限',
    AppErrorKind.format => '返回数据格式异常，请稍后重试',
    _ => fallback,
  };

  // Never log exception messages: native errors can contain signed URLs.
  void log(String operation) => debugPrint(
    '[error] $operation: ${kind.name}${apiCode == null ? '' : ' api=$apiCode'}'
    '${statusCode == null ? '' : ' http=$statusCode'}'
    '${errorType == null ? '' : ' type=$errorType'}',
  );
}
