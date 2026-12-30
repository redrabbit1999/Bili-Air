import 'package:material_ui/material_ui.dart';

import '../../../errors/app_error.dart';
import '../../../shared/author.dart';
import '../../../shared/components/author_avatar.dart';
import '../../../shared/components/error_message.dart';
import '../../../shared/video_metadata.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_theme.dart';
import '../services/video_comment_service.dart';

part 'video_comments_list_widgets.dart';
part 'video_comments_replies.dart';

// 只读视频评论标签页：展示主评论分页、排序切换、长评论折叠展开与楼中楼回复展开，并回调评论总数和作者主页入口。

class VideoCommentsTab extends StatefulWidget {
  const VideoCommentsTab({
    super.key,
    required this.bvid,
    this.service = bilibiliVideoCommentService,
    this.onTotalCountChanged,
    this.onOpenAuthor,
  });

  final String bvid;
  final VideoCommentService service;
  final ValueChanged<int?>? onTotalCountChanged;
  final ValueChanged<Author>? onOpenAuthor;

  @override
  State<VideoCommentsTab> createState() => _VideoCommentsTabState();
}

class _VideoCommentsTabState extends State<VideoCommentsTab> {
  static const _loadMoreThreshold = 320.0;

  CommentSort _sort = CommentSort.hot;
  List<VideoComment> _comments = [];
  int? _totalCount;
  String? _nextOffset;
  bool _hasMore = false;
  bool _loadingInitial = true;
  bool _loadingMore = false;
  Object? _error;
  Object? _loadMoreError;
  int _generation = 0;
  final Map<int, _ReplyState> _replies = {};
  final Set<int> _expandedCommentIds = {};

  @override
  void initState() {
    super.initState();
    _loadFirstPage();
  }

  @override
  void didUpdateWidget(covariant VideoCommentsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bvid == widget.bvid && oldWidget.service == widget.service) {
      return;
    }
    _resetState();
    widget.onTotalCountChanged?.call(null);
    _loadFirstPage();
  }

  void _resetState({CommentSort sort = CommentSort.hot}) {
    _sort = sort;
    _comments = [];
    _totalCount = null;
    _nextOffset = null;
    _hasMore = false;
    _loadingInitial = true;
    _loadingMore = false;
    _error = null;
    _loadMoreError = null;
    _replies.clear();
    _expandedCommentIds.clear();
  }

  Future<void> _loadFirstPage() async {
    final generation = ++_generation;
    try {
      final page = await widget.service.fetchComments(widget.bvid, sort: _sort);
      if (!mounted || generation != _generation) return;
      setState(() {
        _comments = page.items;
        _totalCount = page.totalCount;
        _nextOffset = page.nextOffset;
        _hasMore = page.hasMore;
        _loadingInitial = false;
        _loadingMore = false;
        _error = null;
        _loadMoreError = null;
      });
      widget.onTotalCountChanged?.call(page.totalCount);
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loadingInitial = false;
        _error = error;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingInitial || _loadingMore || !_hasMore) return;
    if (_loadMoreError != null) return;
    final offset = _nextOffset;
    if (offset == null || offset.isEmpty) return;
    final generation = _generation;
    setState(() => _loadingMore = true);
    try {
      final page = await widget.service.fetchComments(
        widget.bvid,
        sort: _sort,
        offset: offset,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        final seenIds = _comments.map((comment) => comment.id).toSet();
        _comments = [
          ..._comments,
          ...page.items.where((comment) => seenIds.add(comment.id)),
        ];
        _nextOffset = page.nextOffset;
        _hasMore = page.hasMore;
        _loadingMore = false;
        _loadMoreError = null;
      });
    } catch (error) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loadingMore = false;
        _loadMoreError = error;
      });
    }
  }

  void _changeSort(CommentSort sort) {
    if (_sort == sort) return;
    setState(() => _resetState(sort: sort));
    _loadFirstPage();
  }

  void _retryFirstPage() {
    setState(() => _resetState());
    _loadFirstPage();
  }

  void _toggleCommentExpanded(int commentId) {
    setState(() {
      if (!_expandedCommentIds.remove(commentId)) {
        _expandedCommentIds.add(commentId);
      }
    });
  }

  void _retryLoadMore() {
    if (_loadingMore) return;
    setState(() => _loadMoreError = null);
    _loadMore();
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification.metrics.extentAfter < _loadMoreThreshold) {
      _loadMore();
    }
    return false;
  }

  _ReplyState _replyStateFor(int commentId) =>
      _replies.putIfAbsent(commentId, _ReplyState.new);

  void _toggleReplies(VideoComment comment) {
    final state = _replyStateFor(comment.id);
    if (state.expanded) {
      setState(() {
        state.expanded = false;
        state.requestId++;
        state.loading = false;
        state.error = null;
      });
      return;
    }
    setState(() {
      state.expanded = true;
      state.error = null;
    });
    if (!state.loaded) {
      _fetchReplies(comment, state, 1);
    }
  }

  void _loadMoreReplies(VideoComment comment, _ReplyState state) {
    if (state.loading || !state.hasMore || state.error != null) return;
    _fetchReplies(comment, state, state.nextPage);
  }

  void _retryReplies(VideoComment comment, _ReplyState state) {
    if (state.loading) return;
    _fetchReplies(comment, state, state.loaded ? state.nextPage : 1);
  }

  Future<void> _fetchReplies(
    VideoComment comment,
    _ReplyState state,
    int page,
  ) async {
    if (state.loading) return;
    final generation = _generation;
    final requestId = ++state.requestId;
    setState(() {
      state.loading = true;
      state.error = null;
    });
    try {
      final result = await widget.service.fetchReplies(
        widget.bvid,
        comment.id,
        page: page,
      );
      if (!mounted ||
          generation != _generation ||
          state.requestId != requestId ||
          !identical(_replies[comment.id], state)) {
        return;
      }
      setState(() {
        if (page <= 1) {
          state.items = List<VideoComment>.of(result.items);
        } else {
          final seenIds = state.items.map((reply) => reply.id).toSet();
          state.items = [
            ...state.items,
            ...result.items.where((reply) => seenIds.add(reply.id)),
          ];
        }
        state.loaded = true;
        state.hasMore = result.hasMore;
        state.nextPage = result.pageNumber + 1;
        state.loading = false;
        state.error = null;
      });
    } catch (error) {
      if (!mounted ||
          generation != _generation ||
          state.requestId != requestId ||
          !identical(_replies[comment.id], state)) {
        return;
      }
      setState(() {
        state.loading = false;
        state.error = error;
      });
    }
  }

  Widget _buildFooter(ThemeData theme) {
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Center(
        child: TextButton(
          onPressed: _retryLoadMore,
          style: TextButton.styleFrom(
            foregroundColor: AppColors.secondaryText,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: theme.textTheme.bodySmall?.copyWith(
              fontSize: AppTheme.captionSize,
              fontWeight: FontWeight.w400,
            ),
          ),
          child: const Text('加载失败，点击重试'),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context, ThemeData theme) {
    if (_loadingInitial && _comments.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _comments.isEmpty) {
      return ErrorMessage(
        message: AppError.from(_error).message('评论加载失败'),
        onRetry: _retryFirstPage,
      );
    }
    if (_comments.isEmpty) {
      return const Center(child: Text('暂无评论'));
    }
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final footerVisible = _loadingMore || _loadMoreError != null;
    return NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: ListView.builder(
        key: PageStorageKey<String>('video-comments-${widget.bvid}'),
        padding: EdgeInsets.fromLTRB(16, 4, 16, 20 + bottomInset),
        itemCount: _comments.length + (footerVisible ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= _comments.length) return _buildFooter(theme);
          final comment = _comments[index];
          return _CommentItem(
            comment: comment,
            showDivider: index < _comments.length - 1,
            expanded: _expandedCommentIds.contains(comment.id),
            replyState: _replies[comment.id],
            onToggleExpanded: _toggleCommentExpanded,
            onOpenAuthor: widget.onOpenAuthor,
            onToggleReplies: _toggleReplies,
            onLoadMoreReplies: _loadMoreReplies,
            onRetryReplies: _retryReplies,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = _totalCount;
    final countLabel = count != null && !_loadingInitial && _error == null
        ? '共 ${formatVideoViews(count)} 条评论'
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _CommentsHeader(
          sort: _sort,
          countLabel: countLabel,
          onSortChanged: _changeSort,
        ),
        Expanded(child: _buildBody(context, Theme.of(context))),
      ],
    );
  }
}

class _ReplyState {
  bool expanded = false;
  bool loaded = false;
  bool loading = false;
  bool hasMore = false;
  int nextPage = 1;
  List<VideoComment> items = [];
  Object? error;
  int requestId = 0;
}
