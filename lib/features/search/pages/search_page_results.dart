part of 'search_page.dart';

// 搜索页搜索执行与结果区：启动/重置搜索、分页加载、风控退避重试、作者投稿合并以及结果列表与头部构建。

mixin _SearchPageResults on _SearchPageBase {
  // 启动搜索：重建作者合并与分页加载结果。
  void _startSearch(String keyword) {
    final query = keyword.trim();
    if (query.isNotEmpty) {
      _submittedKeyword = query;
      _dismissSuggestions();
      _restartBilibili();
    }
  }

  // 分页只依赖搜索接口，作者投稿失败、延迟或风控都不阻塞下一页加载。
  Future<PageResult<PopularVideo>> _fetchBilibiliBatch(
    PageRequest request,
  ) async {
    final keyword = _submittedKeyword,
        page = request.start + 1,
        result = await widget.service.search(keyword: keyword, page: page);
    if (!request.isActive()) {
      return _emptyPageResult;
    }
    final term = keyword.toLowerCase(),
        matched = <PopularVideo>[],
        others = <PopularVideo>[];
    for (final video in result.videos.where(
      (v) => v.isPaid != true && !_authorBvids.contains(v.bvid),
    )) {
      (video.author.toLowerCase().contains(term) ? matched : others).add(video);
    }
    return PageResult(
      items: [...matched, ...others],
      hasMore: result.hasMore,
      nextStart: page,
    );
  }

  // 重新搜索前复位作者投稿、风控重试与连续空页状态。
  void _restartBilibili() {
    _generation++;
    _pageRetryTimer?.cancel();
    _pageRetryTimer = null;
    _pageRetryAttempts = 0;
    _pageRetrying = false;
    _authorTimer?.cancel();
    _authorTimer = null;
    _authorAttempts = 0;
    _resultsKey.currentState?.resetScrollTrigger();
    setState(() {
      _authorVideos.clear();
      _authorBvids.clear();
      _emptyPageStreak = 0;
    });
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    unawaited(_loadAuthors(_submittedKeyword, _generation));
    unawaited(_loadPage(reload: true));
  }

  // 从第 1 页重载或追加下一页；连续空页过多时停止自动补页，避免视口不满时扫描全部页面。
  Future<void> _loadPage({bool reload = false}) async {
    _pageRetryTimer?.cancel();
    if (_pageRetrying) {
      setState(() => _pageRetrying = false);
    }
    final before = _paged.items.length,
        applied = reload ? await _paged.reload() : await _paged.loadMore();
    if (!mounted || !applied) {
      return;
    }
    final added = reload ? _paged.items.length : _paged.items.length - before;
    _pageRetryAttempts = 0;
    _emptyPageStreak = added == 0 ? _emptyPageStreak + 1 : 0;
    if (_paged.hasMore && _emptyPageStreak < _maxEmptyPages) {
      _scheduleAutoFill();
    }
  }

  void _onReloadError(Object error) => _retryRisk(error, reload: true);
  void _onLoadMoreError(Object error) => _retryRisk(error);
  void _retryRisk(Object error, {bool reload = false}) {
    if (!mounted || !_isRiskControl(error)) {
      return;
    }
    widget.service.handleRiskControl();
    final generation = _generation;
    setState(() => _pageRetrying = true);
    _pageRetryTimer = _scheduleRetry(
      _pageRetryTimer,
      generation,
      ++_pageRetryAttempts,
      () {
        _pageRetryTimer = null;
        _loadPage(reload: reload);
      },
    );
  }

  Duration _retryDelay(int attempt) {
    final ms =
        _initialRetryDelay.inMilliseconds * (1 << (attempt - 1).clamp(0, 4));
    return Duration(
      milliseconds: ms < _maxRetryDelay.inMilliseconds
          ? ms
          : _maxRetryDelay.inMilliseconds,
    );
  }

  bool _isStale(int generation) => !mounted || generation != _generation;
  // 页面与作者投稿共用的重试定时器：取消旧定时器，按指数退避触发，过期后丢弃回调。
  Timer _scheduleRetry(
    Timer? previous,
    int generation,
    int attempt,
    VoidCallback onRetry,
  ) {
    previous?.cancel();
    return Timer(_retryDelay(attempt), () {
      if (!_isStale(generation)) {
        onRetry();
      }
    });
  }

  // 作者投稿在后台独立加载并插入结果头部，失败只记日志，风控时静默退避重试。
  Future<void> _loadAuthors(String keyword, int generation) async {
    final collected = <PopularVideo>[];
    var retry = false;
    try {
      for (final author in (await widget.service.findAuthors(
        keyword,
      )).take(3)) {
        if (_isStale(generation)) {
          return;
        }
        try {
          final page = await widget.service.authorVideos(author, 1);
          if (_isStale(generation)) {
            return;
          }
          collected.addAll(page.videos.take(4));
        } catch (failure) {
          AppError.from(failure).log('搜索作者投稿');
          if (_isRiskControl(failure)) {
            retry = true;
            break;
          }
        }
      }
    } catch (failure) {
      AppError.from(failure).log('搜索作者');
      if (!_isRiskControl(failure)) {
        return;
      }
      retry = true;
    }
    if (_isStale(generation)) {
      return;
    }
    if (collected.isNotEmpty) {
      setState(() => _mergeAuthorVideos(collected));
    }
    if (retry) {
      _scheduleAuthorRetry(generation);
    }
  }

  // 过滤付费内容并跳过已有 bvid，将作者投稿插入结果头部。
  void _mergeAuthorVideos(List<PopularVideo> incoming) {
    final pageBvids = {for (final video in _paged.items) video.bvid};
    final additions = incoming
        .where(
          (v) =>
              v.isPaid != true &&
              !pageBvids.contains(v.bvid) &&
              _authorBvids.add(v.bvid),
        )
        .toList();
    if (additions.isNotEmpty) {
      _authorVideos.insertAll(0, additions);
    }
  }

  void _scheduleAuthorRetry(int generation) {
    if (_isStale(generation)) {
      return;
    }
    widget.service.handleRiskControl();
    if (_authorAttempts >= _maxAuthorRiskRetries) {
      return;
    }
    _authorTimer = _scheduleRetry(
      _authorTimer,
      generation,
      ++_authorAttempts,
      () {
        _authorTimer = null;
        unawaited(_loadAuthors(_submittedKeyword, generation));
      },
    );
  }

  bool _isRiskControl(Object? error) =>
      error is BilibiliException && error.isRiskControl;
  // 通知分页内容框架重新检查视口自动补页。
  void _scheduleAutoFill() => _resultsKey.currentState?.scheduleAutoFill();

  Widget _buildResultsArea(ThemeData theme) {
    if (_submittedKeyword.isEmpty) {
      return const SizedBox.shrink();
    }
    return PagedContentList<PopularVideo>(
      key: _resultsKey,
      controller: _paged,
      scrollController: _scrollController,
      threshold: 250,
      onLoadMore: _loadPage,
      canAutoFill: (_) =>
          !_paged.loading &&
          !_paged.loadingMore &&
          _paged.hasMore &&
          _emptyPageStreak < _maxEmptyPages &&
          !_pageRetrying &&
          _paged.error == null &&
          _paged.moreError == null,
      scrollHasMore: (_) => _paged.hasMore,
      scrollLoading: (_) =>
          _paged.loading || _paged.loadingMore || _pageRetrying,
      scrollHasError: (_) => _paged.moreError != null || _paged.error != null,
      footerVisible: (_) => _showPagingFooter,
      isLoading: (_) =>
          _paged.loading || (_pageRetrying && _paged.error != null),
      isEmpty: (_) => _videos.isEmpty,
      header: _buildHeader(theme),
      onRetry: () => _loadPage(reload: true),
      footerLoading: (_) => _paged.loadingMore || _pageRetrying,
      errorMessage: (e) => AppError.from(e).message('搜索失败'),
      footerErrorMessage: (e) => AppError.from(e).message('加载更多失败'),
      emptyBuilder: (context, controller) => PagedEmptyState(
        icon: Icons.video_library_outlined,
        title: '当前已加载结果中没有视频',
        subtitle: _paged.hasMore ? '继续上滑自动加载' : '试试其他关键词',
      ),
      contentBuilder: (context, controller, scrollController, footer) =>
          VideoGrid(
            videos: _videos,
            controller: scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            topPadding: 0,
            bottomSafeArea: !_showPagingFooter,
            onVideoTap: _openVideo,
          ),
    );
  }

  Widget _buildHeader(ThemeData theme) {
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.7),
        videos = _videos,
        small = theme.textTheme.bodySmall?.copyWith(color: muted);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, videoGridSectionSpacing),
      child: Row(
        children: [
          _panelTitle('搜索结果'),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '“$_submittedKeyword”',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: small,
            ),
          ),
          if (videos.isNotEmpty) Text('已加载 ${videos.length} 个', style: small),
        ],
      ),
    );
  }
}
