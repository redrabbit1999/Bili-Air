import '../../shared/popular_video.dart';
import 'playback_queue.dart';
import 'services/media_playback_controller.dart';
import 'services/playback_candidates.dart';
import 'services/video_service.dart';

// 小窗连播上下文、统一解析下一个分集或队列视频的逻辑，以及按分集和连播队列获取单个播放候选并加载下一个可播放视频的逻辑。
typedef NextPlaybackTarget = ({
  PopularVideo video,
  List<VideoPart> parts,
  int partIndex,
});
Future<NextPlaybackTarget?> resolveNextPlaybackTarget({
  required VideoService service,
  required PopularVideo video,
  required List<VideoPart> parts,
  required int partIndex,
  required PlaybackQueue? queue,
  required bool Function() isCancelled,
}) async {
  if (partIndex + 1 < parts.length) {
    return (video: video, parts: parts, partIndex: partIndex + 1);
  }
  final nextVideo = await queue?.nextAfter(video.bvid);
  if (nextVideo == null || isCancelled()) return null;
  final details = await service.fetchDetails(
    nextVideo.bvid,
    initialVideo: nextVideo,
  );
  if (isCancelled()) return null;
  return (video: details.video, parts: details.parts, partIndex: 0);
}

class MiniPlayerPlayback {
  const MiniPlayerPlayback({
    required this.service,
    required this.video,
    required this.parts,
    required this.partIndex,
    required this.queue,
  });
  final VideoService service;
  final PopularVideo video;
  final List<VideoPart> parts;
  final int partIndex;
  final PlaybackQueue? queue;
  VideoPart get part => parts[partIndex];
}

typedef MiniPlayerNextPlayback = ({
  MediaPlaybackController controller,
  MiniPlayerPlayback playback,
  bool recordHistory,
});
Future<MiniPlayerNextPlayback?> loadNextMiniPlayerPlayback({
  required MiniPlayerPlayback current,
  required bool Function() isCancelled,
}) async {
  final target = await resolveNextPlaybackTarget(
    service: current.service,
    video: current.video,
    parts: current.parts,
    partIndex: current.partIndex,
    queue: current.queue,
    isCancelled: isCancelled,
  );
  if (target == null) return null;
  final playback = MiniPlayerPlayback(
    service: current.service,
    video: target.video,
    parts: target.parts,
    partIndex: target.partIndex,
    queue: current.queue,
  );
  final recordHistory = target.video.bvid != current.video.bvid;
  final controller = await _loadController(playback, isCancelled);
  if (controller == null) return null;
  return (
    controller: controller,
    playback: playback,
    recordHistory: recordHistory,
  );
}

Future<MediaPlaybackController?> _loadController(
  MiniPlayerPlayback playback,
  bool Function() isCancelled,
) async {
  final candidate = await playback.service.fetchPlayback(
    playback.video.bvid,
    playback.part.cid,
  );
  if (isCancelled()) return null;
  final speedSteps = await loadDefaultPlaybackSpeedSteps();
  if (isCancelled()) return null;
  return loadPlayableController(
    candidate: candidate,
    budget: PlaybackAttemptBudget(
      timeoutMessage: '小窗播放器初始化超时',
      totalTimeoutMessage: '小窗播放器加载总超时',
    ),
    isActive: () => !isCancelled(),
    failureLogOperation: '小窗加载下一个视频',
    releaseController: (controller) =>
        disposePlaybackController(controller, '释放小窗播放器'),
    speedSteps: speedSteps,
    tolerateSpeedFailure: true,
    speedFailureLogOperation: '应用小窗默认播放速度',
  );
}
