import '../../../errors/bilibili_exception.dart';
import '../../../shared/popular_video.dart';

// 定义视频来源服务通用接口与视频详情、分集、单播放候选等基础模型，并解析分集宽高比元数据。

class VideoPart {
  const VideoPart({required this.cid, required this.title, this.aspectRatio});
  final int cid;
  final String title;
  final double? aspectRatio;
}

// 播放候选：视频地址（DASH 视频轨）、可选的独立音频地址与两者共用的请求头。
class PlaybackCandidate {
  const PlaybackCandidate({
    required this.uri,
    this.audioUri,
    this.headers = const <String, String>{},
  });
  final Uri uri;
  final Uri? audioUri;
  final Map<String, String> headers;
}

double? _aspectRatio(Object? raw) {
  if (raw is! Map) return null;
  double? number(Object? value) => value is num
      ? value.toDouble()
      : value is String
      ? double.tryParse(value)
      : null;
  final width = number(raw['width']), height = number(raw['height']);
  if (width == null || height == null || width <= 0 || height <= 0) return null;
  final rotate = number(raw['rotate']) ?? 0,
      rotated = rotate == 1 || rotate == 90 || rotate == 270;
  final ratio = (rotated ? height : width) / (rotated ? width : height);
  return ratio.isFinite && ratio > 0 ? ratio : null;
}

int _validCid(Object? value) {
  if (value is! int || value <= 0) throw const FormatException('视频分集标识无效');
  return value;
}

class VideoDetails {
  const VideoDetails({
    required this.video,
    required this.description,
    required this.parts,
  });
  final PopularVideo video;
  final String description;
  final List<VideoPart> parts;

  factory VideoDetails.fromJson(Map<String, dynamic> json) {
    if (PopularVideo.paidFromJson(json) == true) {
      throw const PaidVideoException();
    }
    final rootRatio = _aspectRatio(json['dimension']);
    final pages = json['pages'] as List<dynamic>?;
    final parts = pages == null || pages.isEmpty
        ? [
            VideoPart(
              cid: _validCid(json['cid']),
              title: '正片',
              aspectRatio: rootRatio,
            ),
          ]
        : pages.map((item) {
            final page = item as Map<String, dynamic>;
            return VideoPart(
              cid: _validCid(page['cid']),
              title: page['part'] as String? ?? '正片',
              aspectRatio: _aspectRatio(page['dimension']) ?? rootRatio,
            );
          }).toList();
    return VideoDetails(
      video: PopularVideo.fromJson(json),
      description: json['desc'] as String? ?? '',
      parts: parts,
    );
  }
}

// 视频来源服务基类：声明数据获取与播放候选接口，具体来源按需重写。
class VideoService {
  const VideoService();
  Future<VideoDetails> fetchDetails(
    String bvid, {
    PopularVideo? initialVideo,
  }) => throw UnimplementedError();
  Future<List<PopularVideo>> fetchRelated(String bvid) =>
      throw UnimplementedError();
  // 按清晰度偏好获取单个播放候选：按 preferredHeight 选择不高于偏好的最高档。
  Future<PlaybackCandidate> fetchPlayback(
    String bvid,
    int cid, {
    int preferredHeight = 0,
  }) => throw UnimplementedError();
}
