import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/popular_video.dart';
import '../../../shared/author.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_theme.dart';
import '../../history/playback_history.dart';
import '../../following/subscriptions.dart';
import '../../../errors/app_error.dart';
import '../../../shared/components/error_message.dart';
import '../../../shared/components/home_navigation_bar.dart';
import '../../../shared/window_title_bar.dart';
import '../services/bilibili_video_service.dart';
import '../services/video_service.dart';
import '../components/video_player_view.dart';
import '../components/related_videos_tab.dart';
import '../components/video_comments_tab.dart';
import '../components/video_danmaku_tab.dart';
import '../components/video_detail_tabs.dart';
import '../components/video_overview_tab.dart';
import '../mini_player.dart';
import '../mini_player_playback.dart';
import '../playback_queue.dart';

export '../components/video_player_view.dart' show VideoPlayerView;

part 'video_page_chrome.dart';

// 展示播放器与 B 站风格视频详情面板：窄屏上下堆叠（固定 16:9 播放器加延伸到底边的信息面板），宽屏左右分屏（等高播放器容器与圆角描边右栏）；面板内含简介 / 评论 / 弹幕切换标签，统一处理标题栏/安全区、面板展开与滚动、简介选集相关视频、播放历史、小窗交接及自动连播。

class VideoPage extends StatefulWidget {
  const VideoPage({
    super.key,
    required this.bvid,
    this.initialCid,
    this.initialVideo,
    this.queue,
    this.service = const BilibiliVideoService(),
    this.history,
    this.store,
    this.onClose,
  });

  final String bvid;
  final int? initialCid;
  final PopularVideo? initialVideo;
  final PlaybackQueue? queue; // 从作者页“全部播放”进入时携带的连播队列。
  final VideoService service;
  final PlaybackHistory? history;
  final Subscriptions? store;
  final VoidCallback? onClose;

  @override
  State<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<VideoPage> {
  static const double _splitMinWidth = 720,
      _splitMinHeight = 560,
      _splitMaxContentWidth = 1680;
  static final _dragDevices = PointerDeviceKind.values.toSet()
    ..remove(PointerDeviceKind.unknown);

  late Future<VideoDetails> _details;
  Future<List<PopularVideo>>? _related;
  int _partIndex = 0;
  int? _initialCid;
  GlobalKey _overviewKey = GlobalKey();
  final _playerKey = GlobalKey<VideoPlayerViewState>();
  final _miniPlayerReady = ValueNotifier<bool>(false);
  final _playbackPosition = ValueNotifier<Duration>(Duration.zero);
  int _selectedTabIndex = 0;
  int? _commentCount, _danmakuCount;
  bool _descriptionExpanded = false, _episodesExpanded = false;
  bool _partSelectionResolved = false,
      _openingRelated = false,
      _advancingToNextVideo = false;

  @override
  void initState() {
    super.initState();
    _prepareMiniPlayer();
    _details = _fetchDetails();
  }

  @override
  void didUpdateWidget(covariant VideoPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bvid != widget.bvid || oldWidget.service != widget.service) {
      _resetForVideoChange();
    }
  }

  @override
  void dispose() {
    _miniPlayerReady.dispose();
    _playbackPosition.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: WindowTitleBar.instance,
    builder: (context, _) => Scaffold(
      body: LayoutBuilder(
        builder: (context, c) => FutureBuilder<VideoDetails>(
          future: _details,
          builder: (context, s) =>
              _buildDetails(s, split: _shouldUseSplitLayout(c.biggest)),
        ),
      ),
    ),
  );

  Widget _buildDetails(
    AsyncSnapshot<VideoDetails> snapshot, {
    required bool split,
  }) {
    if (snapshot.connectionState != ConnectionState.done) {
      return _placeholder(const Center(child: CircularProgressIndicator()));
    }
    if (snapshot.hasError || !snapshot.hasData) {
      return _placeholder(
        ErrorMessage(
          message: AppError.from(snapshot.error).message('视频信息加载失败'),
          onRetry: _retryDetails,
        ),
      );
    }
    final details = snapshot.data!;
    if (!_partSelectionResolved) {
      final index = details.parts.indexWhere((part) => part.cid == _initialCid);
      if (_initialCid != null && index < 0) {
        return _placeholder(
          ErrorMessage(message: '所选分集不可用，请重试或重新打开视频', onRetry: _retryDetails),
        );
      }
      if (index >= 0) _partIndex = index;
      _partSelectionResolved = true;
    }
    final part = details.parts[_partIndex];
    final player = VideoPlayerView(
      key: _playerKey,
      bvid: widget.bvid,
      cid: part.cid,
      service: widget.service,
      autoFullscreenInLandscape: !split,
      onClose: _close,
      initialAspectRatio: part.aspectRatio,
      fillAvailable: split,
      titleBarControls: WindowTitleBar.instance.metrics.enabled,
      positionNotifier: _playbackPosition,
      onPlaybackStarted: () => _recordPlayback(details.video),
      onPlaybackCompleted: () => _onPlaybackCompleted(details),
      onMiniPlayerReadyChanged: (ready) {
        if (mounted) _miniPlayerReady.value = ready;
      },
      miniPlayerPlayback: MiniPlayerPlayback(
        service: widget.service,
        video: details.video,
        parts: details.parts,
        partIndex: _partIndex,
        queue: widget.queue,
      ),
    );
    final overview = VideoOverviewTab(
      key: _overviewKey,
      details: details,
      partIndex: _partIndex,
      store: widget.store,
      onOpenAuthor: _openAuthor,
      onSelectPart: _switchPart,
      descriptionExpanded: _descriptionExpanded,
      episodesExpanded: _episodesExpanded,
      onToggleDescription: () =>
          setState(() => _descriptionExpanded = !_descriptionExpanded),
      onToggleEpisodes: () =>
          setState(() => _episodesExpanded = !_episodesExpanded),
      relatedSection: RelatedVideosView(
        future: _relatedFor(),
        onRetry: _retryRelated,
        onVideoTap: (video) => unawaited(_openRelated(video)),
      ),
    );
    final comments = VideoCommentsTab(
      key: ValueKey('video-comments-${widget.bvid}'),
      bvid: widget.bvid,
      onTotalCountChanged: (value) => _setCount(value, danmaku: false),
      onOpenAuthor: _openAuthor,
    );
    final danmaku = VideoDanmakuTab(
      key: ValueKey('video-danmaku-${part.cid}'),
      cid: part.cid,
      positionListenable: _playbackPosition,
      onCountChanged: (value) => _setCount(value, danmaku: true),
    );
    final panelContent = VideoDetailTabs(
      selectedIndex: _selectedTabIndex,
      onSelectedIndexChanged: (i) {
        if (i != _selectedTabIndex) setState(() => _selectedTabIndex = i);
      },
      overview: overview,
      comments: comments,
      danmaku: danmaku,
      commentCount: _commentCount,
      danmakuCount: _danmakuCount,
    );
    final title = details.video.title;
    return _pageFrame(
      split
          ? _splitContent(player, panelContent)
          : _stackedContent(player, panelContent),
      title,
    );
  }

  void _setCount(int? value, {required bool danmaku}) {
    if (!mounted || value == (danmaku ? _danmakuCount : _commentCount)) return;
    setState(() {
      if (danmaku) {
        _danmakuCount = value;
      } else {
        _commentCount = value;
      }
    });
  }

  Future<VideoDetails> _fetchDetails() => widget.service.fetchDetails(
    widget.bvid,
    initialVideo: widget.initialVideo,
  );

  Future<List<PopularVideo>> _relatedFor() =>
      _related ??= widget.service.fetchRelated(widget.bvid);

  void _retryRelated() =>
      setState(() => _related = widget.service.fetchRelated(widget.bvid));

  void _showMessage(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _resetForVideoChange() {
    _partIndex = 0;
    _selectedTabIndex = 0;
    _commentCount = _danmakuCount = null;
    _playbackPosition.value = Duration.zero;
    _descriptionExpanded = _episodesExpanded = _partSelectionResolved =
        _advancingToNextVideo = false;
    _overviewKey = GlobalKey();
    _related = null;
    _miniPlayerReady.value = false;
    _prepareMiniPlayer();
    _details = _fetchDetails();
  }

  void _retryDetails() => setState(() {
    _details = _fetchDetails();
    _related = null;
  });

  Future<void> _recordPlayback(PopularVideo video) async {
    try {
      await (widget.history ?? playbackHistory).record(video);
    } catch (_) {
      _showMessage('播放历史保存失败');
    }
  }

  void _openAuthor(Author author) {
    if (author.id <= 0) return;
    _playerKey.currentState?.pause();
    context.push('/author/${author.id}', extra: author);
  }

  void _prepareMiniPlayer() {
    _initialCid = widget.initialCid;
    if (!const {
      TargetPlatform.iOS,
      TargetPlatform.macOS,
    }.contains(defaultTargetPlatform)) {
      return;
    }
    _initialCid ??= miniPlayer.activeCid(widget.bvid);
    miniPlayer.closeIfDifferent(widget.bvid);
  }

  void _close() => (widget.onClose ?? (() => context.go('/popular')))();
  void _enterMiniPlayer() => _playerKey.currentState?.enterMiniPlayer();

  void _switchPart(int index) {
    if (index != _partIndex) {
      setState(() {
        _partIndex = index;
        _danmakuCount = null;
        _playbackPosition.value = Duration.zero;
      });
    }
  }

  // 播完优先切到下一集，最后一集再按连播队列打开下一个视频。
  Future<void> _onPlaybackCompleted(VideoDetails details) async {
    if (!mounted || _advancingToNextVideo) return;
    _advancingToNextVideo = true;
    NextPlaybackTarget? target;
    try {
      target = await resolveNextPlaybackTarget(
        service: widget.service,
        video: details.video,
        parts: details.parts,
        partIndex: _partIndex,
        queue: widget.queue,
        isCancelled: () => !mounted,
      );
    } catch (error) {
      AppError.from(error).log('加载下一个视频');
      _showMessage('加载下一个视频失败，请手动选择视频');
    }
    if (!mounted || target == null) {
      _advancingToNextVideo = false;
      return;
    }
    if (target.video.bvid == details.video.bvid) {
      _advancingToNextVideo = false;
      return _switchPart(target.partIndex);
    }
    final next = target.video;
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) {
      _advancingToNextVideo = false;
      return;
    }
    try {
      context.pushReplacement(
        '/video/${next.bvid}',
        extra: VideoRouteExtra(video: next, queue: widget.queue),
      );
    } catch (error) {
      AppError.from(error).log('打开下一个视频');
      _advancingToNextVideo = false;
    }
  }

  Future<void> _openRelated(PopularVideo video) async {
    if (_openingRelated) return;
    _openingRelated = true;
    final player = _playerKey.currentState?..suspendForRelatedVideo();
    try {
      await context.push<void>('/video/${video.bvid}', extra: video);
    } catch (error) {
      AppError.from(error).log('打开相关视频');
    } finally {
      _openingRelated = false;
      if (mounted && identical(_playerKey.currentState, player)) {
        unawaited(player?.resumeAfterRelatedVideo());
      }
    }
  }
}
