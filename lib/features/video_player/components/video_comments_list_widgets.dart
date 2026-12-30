part of 'video_comments_tab.dart';

// 视频评论列表展示组件：评论头部计数与排序切换、评论条目、作者头像入口、置顶标识及长评论折叠内容。

const _collapsedCommentMaxLines = 4;
const _sortControlHeight = 26.0;

class _CommentsHeader extends StatelessWidget {
  const _CommentsHeader({
    required this.sort,
    required this.countLabel,
    required this.onSortChanged,
  });

  final CommentSort sort;
  final String? countLabel;
  final ValueChanged<CommentSort> onSortChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 11, 4),
      child: Row(
        children: [
          Expanded(
            child: countLabel == null
                ? const SizedBox.shrink()
                : Text(
                    countLabel!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: AppTheme.captionSize,
                      color: AppColors.secondaryText,
                      height: 1.3,
                    ),
                  ),
          ),
          const SizedBox(width: 8),
          _buildSortToggle(theme),
        ],
      ),
    );
  }

  Widget _buildSortToggle(ThemeData theme) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildSortButton(theme, CommentSort.hot, '热门'),
        _buildSortButton(theme, CommentSort.latest, '最新'),
      ],
    );
  }

  Widget _buildSortButton(ThemeData theme, CommentSort sort, String label) {
    final selected = this.sort == sort;
    final foreground = selected
        ? theme.colorScheme.primary
        : AppColors.mutedForeground;
    return Semantics(
      button: true,
      selected: selected,
      label: '按$label排序',
      excludeSemantics: true,
      child: TextButton(
        key: ValueKey('video-comments-sort-${sort.name}'),
        onPressed: () => onSortChanged(sort),
        style: TextButton.styleFrom(
          minimumSize: const Size(0, _sortControlHeight),
          maximumSize: const Size(double.infinity, _sortControlHeight),
          padding: const EdgeInsets.symmetric(horizontal: 5),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          backgroundColor: Colors.transparent,
          disabledBackgroundColor: Colors.transparent,
          foregroundColor: foreground,
          disabledForegroundColor: foreground,
          overlayColor: Colors.transparent,
        ),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.2,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                color: foreground,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CommentItem extends StatelessWidget {
  const _CommentItem({
    required this.comment,
    required this.showDivider,
    required this.expanded,
    required this.replyState,
    required this.onToggleExpanded,
    required this.onOpenAuthor,
    required this.onToggleReplies,
    required this.onLoadMoreReplies,
    required this.onRetryReplies,
  });

  final VideoComment comment;
  final bool showDivider;
  final bool expanded;
  final _ReplyState? replyState;
  final ValueChanged<int> onToggleExpanded;
  final ValueChanged<Author>? onOpenAuthor;
  final ValueChanged<VideoComment> onToggleReplies;
  final void Function(VideoComment, _ReplyState) onLoadMoreReplies;
  final void Function(VideoComment, _ReplyState) onRetryReplies;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final publishedAt = comment.createdAt == null
        ? null
        : formatVideoPublishedAt(
            comment.createdAt!.millisecondsSinceEpoch ~/ 1000,
          );
    final metaStyle = theme.textTheme.bodySmall?.copyWith(
      fontSize: AppTheme.captionSize,
      color: AppColors.white.withValues(alpha: 0.48),
      height: 1.3,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildAvatar(comment),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            comment.authorName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontSize: AppTheme.bodySize,
                              fontWeight: FontWeight.w500,
                              color: AppColors.white.withValues(alpha: 0.88),
                              height: 1.2,
                            ),
                          ),
                        ),
                        if (comment.isTop) ...[
                          const SizedBox(width: 6),
                          _buildTopBadge(theme),
                        ],
                      ],
                    ),
                    const SizedBox(height: 5),
                    _buildCommentContent(context, comment, theme),
                    if (publishedAt != null || comment.likes > 0) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (publishedAt != null)
                            Text(publishedAt, style: metaStyle),
                          if (comment.likes > 0)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.thumb_up_outlined,
                                  size: 12,
                                  color: AppColors.white.withValues(
                                    alpha: 0.48,
                                  ),
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  formatVideoViews(comment.likes),
                                  style: metaStyle,
                                ),
                              ],
                            ),
                        ],
                      ),
                    ],
                    _CommentRepliesSection(
                      comment: comment,
                      state: replyState,
                      onToggle: () => onToggleReplies(comment),
                      onLoadMore: (state) => onLoadMoreReplies(comment, state),
                      onRetry: (state) => onRetryReplies(comment, state),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (showDivider)
          Divider(
            height: 1,
            thickness: 1,
            color: AppColors.white.withValues(alpha: 0.06),
          ),
      ],
    );
  }

  Widget _buildAvatar(VideoComment comment) {
    final canOpen = onOpenAuthor != null && comment.authorId > 0;
    final avatar = AuthorAvatar(url: comment.authorAvatar);
    if (!canOpen) return avatar;
    return Semantics(
      button: true,
      label: '查看${comment.authorName}的主页',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () {
            onOpenAuthor!(
              Author(
                id: comment.authorId,
                name: comment.authorName,
                avatar: comment.authorAvatar,
              ),
            );
          },
          child: avatar,
        ),
      ),
    );
  }

  Widget _buildTopBadge(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: AppColors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        '置顶',
        style: theme.textTheme.bodySmall?.copyWith(
          fontSize: 10,
          fontWeight: FontWeight.w500,
          color: AppColors.secondaryText,
          height: 1.2,
        ),
      ),
    );
  }

  Widget _buildCommentContent(
    BuildContext context,
    VideoComment comment,
    ThemeData theme,
  ) {
    final style = theme.textTheme.bodyMedium?.copyWith(
      fontSize: AppTheme.bodySize,
      height: 1.5,
      color: AppColors.white.withValues(alpha: 0.9),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(
            text: comment.content,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          maxLines: _collapsedCommentMaxLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
        )..layout(maxWidth: constraints.maxWidth);
        final exceeds = painter.didExceedMaxLines;
        painter.dispose();
        final showToggle = expanded || exceeds;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              comment.content,
              maxLines: expanded ? null : _collapsedCommentMaxLines,
              overflow: expanded ? TextOverflow.visible : TextOverflow.ellipsis,
              style: style,
            ),
            if (showToggle)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: _ReplyAction(
                    expanded ? '收起' : '展开',
                    () => onToggleExpanded(comment.id),
                    horizontalPadding: 0,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
