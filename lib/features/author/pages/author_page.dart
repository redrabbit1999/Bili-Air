import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../errors/app_error.dart';
import '../../../shared/author.dart';
import '../../../shared/components/author_avatar.dart';
import '../../../shared/components/error_message.dart';
import '../../../shared/components/page_title_scaffold.dart';
import '../../../shared/components/paged_content_list.dart';
import '../../../shared/components/paged_items_controller.dart';
import '../../../shared/components/paged_scroll.dart';
import '../../../shared/components/video_grid.dart';
import '../../../shared/popular_video.dart';
import '../../../shared/video_metadata.dart';
import '../../../theme/app_colors.dart';
import '../../following/components/subscription_button.dart';
import '../../following/subscriptions.dart';
import '../../video_player/playback_queue.dart';
import '../services/author_service.dart';

part 'author_page_header.dart';

// 作者页：加载作者资料、管理投稿分页与播放队列，并组合头部区块与投稿网格。

class AuthorPage extends StatefulWidget {
  const AuthorPage({
    super.key,
    required this.id,
    this.initialAuthor,
    this.service = const AuthorService(),
  });
  final int id;
  final Author? initialAuthor;
  final AuthorService service;
  @override
  State<AuthorPage> createState() => _AuthorPageState();
}

class _AuthorPageState extends State<AuthorPage> {
  final _videosListKey = GlobalKey<PagedContentListState<PopularVideo>>();
  final _scrollController = ScrollController();
  late final _videos = PagedItemsController<PopularVideo>(
    fetchPage: _fetchVideoPage,
    idOf: (video) => video.bvid,
    onLoadMoreError: (error) => AppError.from(error).log('加载作者投稿'),
  );
  late Future<Author> _author;
  Author? _videoAuthor;
  bool _videoStarted = false;
  int _authorLoadVersion = 0, _nextPage = 2;
  AuthorVideoSort _sort = AuthorVideoSort.latest;

  @override
  void initState() {
    super.initState();
    _loadAuthor();
  }

  @override
  void dispose() {
    _videos.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AuthorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id || oldWidget.service != widget.service) {
      _loadAuthor();
    }
  }

  Author? get _initialAuthor =>
      widget.initialAuthor?.id == widget.id ? widget.initialAuthor : null;

  void _loadAuthor() {
    final version = ++_authorLoadVersion;
    // 入口作者信息仅用于首帧展示，始终请求最新资料并回写订阅缓存。
    _author = _fetchAuthor(version);
    _sort = AuthorVideoSort.latest;
    _resetVideos();
  }

  Future<Author> _fetchAuthor(int version) async {
    try {
      final fresh = await widget.service.fetchAuthor(widget.id);
      if (mounted && version == _authorLoadVersion) {
        if (_videoAuthor != null) _videoAuthor = fresh;
        unawaited(
          subscriptions.updateAuthor(fresh).catchError((Object error) {
            AppError.from(error).log('保存作者信息');
          }),
        );
      }
      return fresh;
    } catch (error) {
      if (mounted && version == _authorLoadVersion && _initialAuthor != null) {
        AppError.from(error).log('加载作者信息');
      }
      rethrow;
    }
  }

  void _resetVideos() {
    _videoAuthor = null;
    _videoStarted = false;
    _nextPage = 2;
    _videosListKey.currentState?.resetScrollTrigger();
    _videos.reset();
    if (_scrollController.hasClients) _scrollController.jumpTo(0);
  }

  void _selectSort(AuthorVideoSort sort) {
    if (sort == _sort) return;
    setState(() {
      _sort = sort;
      _resetVideos();
    });
  }

  // 首屏加载在作者信息就绪后的首帧触发，保持与原 FutureBuilder 一致的按需加载时机。
  void _ensureVideos(Author author) {
    if (_videoAuthor != null) return;
    _videoAuthor = author;
    final version = _authorLoadVersion;
    scheduleMicrotask(() async {
      if (!mounted ||
          version != _authorLoadVersion ||
          _videoAuthor == null ||
          _videoStarted) {
        return;
      }
      _videoStarted = true;
      final applied = await _videos.reload();
      if (mounted && applied && _videos.hasMore) {
        _videosListKey.currentState?.scheduleAutoFill();
      }
    });
  }

  Future<PageResult<PopularVideo>> _fetchVideoPage(PageRequest request) async {
    final result = await widget.service.fetchVideoPage(
      _videoAuthor!,
      request.start + 1,
      sort: _sort,
    );
    return request.isActive()
        ? PageResult(
            items: result.videos,
            hasMore: result.hasMore,
            nextStart: request.start + 1,
          )
        : const PageResult<PopularVideo>(items: [], hasMore: false);
  }

  Future<void> _loadMore() async {
    if (await _videos.loadMore() && mounted) _nextPage++;
  }

  // 以当前排序和已加载投稿创建队列，播到末尾时再通过同一服务按需补页。
  void _playAll(Author author, List<PopularVideo> videos) {
    if (videos.isEmpty) return;
    final first = videos.first, sort = _sort, service = widget.service;
    var nextPage = _nextPage;
    final queue = PlaybackQueue(
      videos: videos,
      hasMore: _videos.hasMore,
      loadMore: () async {
        final result = await service.fetchVideoPage(
          author,
          nextPage,
          sort: sort,
        );
        nextPage++;
        return PlaybackPage(videos: result.videos, hasMore: result.hasMore);
      },
    );
    context.push(
      '/video/${first.bvid}',
      extra: VideoRouteExtra(video: first, queue: queue),
    );
  }

  Widget _buildVideos(Author author) => PagedContentList<PopularVideo>(
    key: _videosListKey,
    controller: _videos,
    scrollController: _scrollController,
    threshold: 250,
    onLoadMore: _loadMore,
    isLoading: (controller) => !_videoStarted || controller.loading,
    onRetry: () => setState(_resetVideos),
    errorMessage: (error) => AppError.from(error).message('作者视频加载失败'),
    emptyBuilder: (context, controller) => const PagedEmptyState(
      icon: Icons.video_library_outlined,
      title: '暂无可显示的投稿',
    ),
    header: _buildHeader(author),
    footerVisible: (controller) =>
        controller.loadingMore || controller.moreError != null,
    footerErrorMessage: (error) => AppError.from(error).message('加载更多失败'),
    contentBuilder: (context, controller, scrollController, footer) =>
        VideoGrid(
          videos: controller.items,
          controller: scrollController,
          topPadding: 0,
          bottomSafeArea: true,
          onVideoTap: (video) =>
              context.push('/video/${video.bvid}', extra: video),
        ),
  );

  @override
  Widget build(BuildContext context) => PageTitleScaffold(
    title: '作者主页',
    centerTitle: false,
    body: FutureBuilder<Author>(
      future: _author,
      builder: (context, snapshot) {
        final data = snapshot.data?.id == widget.id
            ? snapshot.data
            : _initialAuthor;
        if (data == null && snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (data == null) {
          return ErrorMessage(
            message: AppError.from(snapshot.error).message('作者信息加载失败'),
            onRetry: () => setState(_loadAuthor),
          );
        }
        _ensureVideos(data);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHero(data),
            Expanded(child: _buildVideos(data)),
          ],
        );
      },
    ),
  );
}
