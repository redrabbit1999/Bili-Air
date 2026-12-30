import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../errors/app_error.dart';
import '../../../shared/components/paged_content_list.dart';
import '../../../shared/components/paged_items_controller.dart';
import '../../../shared/components/paged_scroll.dart';
import '../../../shared/components/video_grid.dart';
import '../../../shared/popular_video.dart';
import '../services/recommendation_service.dart';

// 展示推荐视频网格，处理搜索和设置入口、加载、刷新和错误状态。

final _recommendationService = RecommendationService();
final _sessionSeenVideoIds = <String>{};

class PopularPage extends StatefulWidget {
  const PopularPage({super.key});
  @override
  State<PopularPage> createState() => _PopularPageState();
}

class _PopularPageState extends State<PopularPage> {
  final _scrollController = ScrollController();
  late final PagedItemsController<PopularVideo> _paged;
  bool _refreshing = false, _moreUnavailable = false, _lastReloadEmpty = false;
  String? _refreshMessage;
  bool get _empty => _paged.items.isEmpty;
  bool get _canLoadMore =>
      !_moreUnavailable &&
      !_refreshing &&
      !_paged.loadingMore &&
      _paged.moreError == null;

  @override
  void initState() {
    super.initState();
    _paged = PagedItemsController<PopularVideo>(
      fetchPage: _fetchPage,
      idOf: (v) => v.bvid,
      onReloadError: _onReloadError,
    );
    _paged.reload();
  }

  @override
  void dispose() {
    _paged.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  // 单批推荐：按代际校验结果、过滤付费与已见视频，并记录本批新增用于跨刷新去重。
  Future<PageResult<PopularVideo>> _fetchPage(PageRequest request) async {
    final videos = await _recommendationService.fetchFreshVideos(
      seenVideoIds: {..._sessionSeenVideoIds},
      isCurrent: request.isActive,
    );
    if (!request.isActive()) {
      return const PageResult(items: [], hasMore: true, nextStart: 1);
    }
    final seen = {..._sessionSeenVideoIds};
    final unique = videos
        .where((video) => video.isPaid != true && seen.add(video.bvid))
        .toList();
    _sessionSeenVideoIds.addAll(unique.map((video) => video.bvid));
    if (request.start == 0) {
      _lastReloadEmpty = unique.isEmpty;
      if (unique.isEmpty && !_empty) {
        return PageResult(
          items: _paged.items.toList(),
          hasMore: true,
          nextStart: 1,
        );
      }
    }
    return PageResult(items: unique, hasMore: true, nextStart: 1);
  }

  // 保留已有列表刷新失败时由控制器保留列表，这里仅提示轻消息。
  void _onReloadError(Object error) {
    if (mounted && !_empty) {
      setState(
        () => _refreshMessage = AppError.from(error).message('刷新失败，请重试'),
      );
    }
  }

  Future<void> _reload({bool scrollToTop = false}) async {
    if (_refreshing) return;
    setState(() {
      _refreshing = true;
      _refreshMessage = null;
    });
    final applied = await _paged.reload(keepItems: !_empty);
    if (!mounted) return;
    if (applied &&
        !_lastReloadEmpty &&
        scrollToTop &&
        _scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    setState(() {
      _refreshing = false;
      if (!applied) return;
      if (_lastReloadEmpty) {
        _refreshMessage = '暂时没有新视频，可以再次刷新';
      } else {
        _moreUnavailable = false;
      }
    });
  }

  Future<void> _loadMore() async {
    if (_refreshing || _paged.loading || _paged.loadingMore) return;
    if (_moreUnavailable) setState(() => _moreUnavailable = false);
    final before = _paged.items.length, applied = await _paged.loadMore();
    if (mounted && applied && _paged.items.length == before) {
      setState(() => _moreUnavailable = true);
    }
  }

  Widget _buildFooter() => SafeArea(
    top: false,
    child: _paged.loadingMore
        ? const Padding(
            padding: EdgeInsets.all(12),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ),
          )
        : TextButton(
            onPressed: _loadMore,
            child: Text(
              _paged.moreError != null
                  ? AppError.from(_paged.moreError).message('加载更多失败，点击重试')
                  : '暂无新视频，点击重试',
            ),
          ),
  );

  Widget _buildContent(BuildContext context) => PagedContentList<PopularVideo>(
    controller: _paged,
    scrollController: _scrollController,
    threshold: 250,
    onLoadMore: _loadMore,
    autoFill: false,
    scrollHasMore: (_) => !_empty,
    scrollLoading: (_) => !_canLoadMore,
    onRefresh: _reload,
    scrollBehavior: mouseDragScrollBehavior,
    onRetry: _reload,
    errorMessage: (error) => AppError.from(error).message('推荐视频加载失败'),
    emptyBuilder: (context, controller) => PagedEmptyState(
      icon: Icons.local_fire_department_outlined,
      title: _refreshMessage ?? '暂无新视频',
      subtitle: _refreshMessage == null ? '可以再次刷新' : null,
      actionLabel: '刷新',
      onAction: () => _reload(scrollToTop: true),
    ),
    footerVisible: (controller) =>
        !_empty &&
        (_paged.loadingMore || _paged.moreError != null || _moreUnavailable),
    footerBuilder: (context, controller) => _buildFooter(),
    contentBuilder: (context, controller, scrollController, _) => VideoGrid(
      videos: controller.items,
      controller: scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      bottomSafeArea:
          !controller.loadingMore &&
          controller.moreError == null &&
          !_moreUnavailable,
      onVideoTap: (video) => context.push('/video/${video.bvid}', extra: video),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _paged,
    builder: (context, _) => SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_refreshMessage != null && !_empty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Text(_refreshMessage!),
            ),
          Expanded(child: _buildContent(context)),
        ],
      ),
    ),
  );
}
