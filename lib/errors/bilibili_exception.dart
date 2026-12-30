// 定义 Bilibili 接口返回的异常及其状态信息。

class BilibiliException extends FormatException {
  const BilibiliException(
    super.message, {
    this.code,
    this.statusCode,
    this.requiresVerification = false,
  });

  final int? code;
  final int? statusCode;
  final bool requiresVerification;

  bool get isRiskControl =>
      requiresVerification ||
      code == -352 ||
      code == -412 ||
      statusCode == 412 ||
      statusCode == 429;
}

// 明确识别到需要付费或充电权限时，不再将试看当作完整视频。
class PaidVideoException implements Exception {
  const PaidVideoException();
}
