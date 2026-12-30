part of 'video_comments_tab.dart';

// 视频评论楼中楼回复区域：预览/已加载回复列表、展开收起与加载更多操作、错误重试提示及操作按钮。

class _CommentRepliesSection extends StatelessWidget {
  const _CommentRepliesSection({
    required this.comment,
    required this.state,
    required this.onToggle,
    required this.onLoadMore,
    required this.onRetry,
  });

  final VideoComment comment;
  final _ReplyState? state;
  final VoidCallback onToggle;
  final ValueChanged<_ReplyState> onLoadMore;
  final ValueChanged<_ReplyState> onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final expanded = state?.expanded ?? false;
    final loading = expanded && (state?.loading ?? false);
    final loaded = expanded && (state?.loaded ?? false);
    final error = expanded ? state?.error : null;
    final previews = comment.previewReplies.take(3).toList(growable: false);
    final replies = loaded && state!.items.isNotEmpty ? state!.items : previews;
    final canExpand = comment.replyCount > 0;
    final showContainer = replies.isNotEmpty;
    final showAction = canExpand || expanded;
    if (!showContainer && !showAction) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showContainer) _buildReplyContainer(replies, theme),
          if (showAction)
            Padding(
              padding: EdgeInsets.only(top: showContainer ? 2 : 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 4,
                    runSpacing: 0,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (!expanded && canExpand)
                        _ReplyAction('展开 ${comment.replyCount} 条回复', onToggle),
                      if (expanded) _ReplyAction('收起回复', onToggle),
                      if (expanded &&
                          loaded &&
                          (state?.hasMore ?? false) &&
                          !loading &&
                          error == null)
                        _ReplyAction('加载更多回复', () => onLoadMore(state!)),
                      if (loading)
                        const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 4,
                          ),
                          child: SizedBox(
                            width: 12,
                            height: 12,
                            child: CircularProgressIndicator(strokeWidth: 1.6),
                          ),
                        ),
                    ],
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              AppError.from(error).message('回复加载失败'),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: AppTheme.captionSize,
                                color: AppColors.secondaryText,
                                height: 1.3,
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          _ReplyAction('重试', () => onRetry(state!)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildReplyContainer(List<VideoComment> replies, ThemeData theme) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        color: AppColors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < replies.length; i++) ...[
            if (i > 0) const SizedBox(height: 4),
            _buildReplyText(replies[i], theme),
          ],
        ],
      ),
    );
  }

  Widget _buildReplyText(VideoComment reply, ThemeData theme) {
    final base = theme.textTheme.bodySmall?.copyWith(
      fontSize: AppTheme.captionSize,
      height: 1.45,
    );
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '${reply.authorName}: ',
            style: base?.copyWith(
              fontWeight: FontWeight.w500,
              color: AppColors.secondaryText,
            ),
          ),
          TextSpan(
            text: reply.content,
            style: base?.copyWith(
              fontWeight: FontWeight.w400,
              color: AppColors.white.withValues(alpha: 0.78),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReplyAction extends StatelessWidget {
  const _ReplyAction(this.label, this.onTap, {this.horizontalPadding = 4});

  final String label;
  final VoidCallback onTap;
  final double horizontalPadding;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: AppColors.secondaryText,
        padding: EdgeInsets.symmetric(
          horizontal: horizontalPadding,
          vertical: 2,
        ),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
        textStyle: const TextStyle(
          fontSize: AppTheme.captionSize,
          fontWeight: FontWeight.w400,
          height: 1.3,
        ),
      ),
      child: Text(label),
    );
  }
}
