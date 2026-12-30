import 'package:material_ui/material_ui.dart';

import '../../../shared/author.dart';
import '../../../shared/components/author_avatar.dart';
import '../../../shared/video_metadata.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_theme.dart';
import '../../following/components/subscription_button.dart';
import '../../following/subscriptions.dart';
import '../services/video_service.dart';
import 'episode_panel.dart';
import 'expand_toggle_button.dart';

// 作为宽窄屏共用的单一连续信息面板内容（由页面套入圆角描边深灰容器并承担其中唯一滚动）：按顺序展示作者与订阅入口→标题→播放信息→「简介」标题与一行可展开简介→内嵌选集→内嵌相关视频。

class VideoOverviewTab extends StatelessWidget {
  const VideoOverviewTab({
    super.key,
    required this.details,
    required this.partIndex,
    required this.onOpenAuthor,
    required this.onSelectPart,
    required this.onToggleEpisodes,
    required this.descriptionExpanded,
    required this.onToggleDescription,
    this.episodesExpanded = false,
    this.store,
    this.relatedSection,
  });

  final VideoDetails details;
  final int partIndex;
  final ValueChanged<Author> onOpenAuthor;
  final ValueChanged<int> onSelectPart;
  final VoidCallback onToggleEpisodes, onToggleDescription;
  final bool descriptionExpanded, episodesExpanded;
  final Subscriptions? store;
  // 连续滚动内容流末尾内嵌的相关视频区块。
  final Widget? relatedSection;

  // 简介区默认展示标题与一行预览并超出省略，展开后显示完整正文；短简介且无需展开时不显示按钮。
  // 展开状态由页面持有：跨越分屏阈值时保留，切换视频时由页面重置为默认收起。
  Widget _descriptionSection(
    BuildContext context,
    ThemeData theme,
    String text,
  ) {
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: AppColors.white.withValues(alpha: 0.82),
      height: 1.55,
    );
    final expanded = descriptionExpanded;
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: DefaultTextStyle.of(context).style.merge(style),
          ),
          maxLines: 1,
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
            Row(
              children: [
                Expanded(
                  child: Text(
                    '简介',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (showToggle)
                  // 简介展开/收起按钮与选集面板共用同一实现，圆角、内边距、字号、图标尺寸与间距一致，不做额外水平内缩，右边缘与选集标题行对齐。
                  ExpandToggleButton(
                    key: const ValueKey('video-overview-description-toggle'),
                    expanded: expanded,
                    label: expanded ? '收起' : '展开',
                    semanticLabel: expanded ? '收起' : '展开',
                    onTap: onToggleDescription,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              text,
              key: const ValueKey('video-overview-description'),
              maxLines: expanded ? null : 1,
              overflow: expanded ? TextOverflow.visible : TextOverflow.ellipsis,
              style: style,
            ),
          ],
        );
      },
    );
  }

  Widget _buildAuthorRow(ThemeData theme, Author? author) {
    final video = details.video;
    return Row(
      spacing: 8,
      children: [
        Expanded(
          child: Align(
            alignment: Alignment.centerLeft,
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                key: const ValueKey('video-author-link'),
                borderRadius: BorderRadius.circular(22),
                onTap: author == null ? null : () => onOpenAuthor(author),
                child: Semantics(
                  button: author != null,
                  label: '查看${video.author}的主页',
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 10,
                      children: [
                        AuthorAvatar(url: video.authorAvatar),
                        Flexible(
                          child: Text(
                            video.author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (author != null) SubscriptionButton(author: author, store: store),
      ],
    );
  }

  // 内容区块之间的细分隔线：宽窄屏统一沿用宽屏样式，垂直留白 14 并绘制 1px 低透明度白线，避免双倍间距或多余分割线。
  Widget _buildSectionSeparator() => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Divider(
      height: 1,
      thickness: 1,
      color: AppColors.white.withValues(alpha: 0.08),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final videoTitleStyle = theme.textTheme.titleLarge?.copyWith(
      fontSize: AppTheme.pageTitleSize,
      fontWeight: FontWeight.w500,
      height: 1.3,
      color: AppColors.white,
    );
    final details = this.details,
        video = details.video,
        authorId = video.authorId;
    final author = authorId != null && authorId > 0
        ? Author(id: authorId, name: video.author, avatar: video.authorAvatar)
        : null;
    final publishedAt = formatVideoPublishedAt(video.publishedAt);
    // 简介去除首尾空白后为空或仅为「-」时整块隐藏，不占据区块与分隔间距。
    final descriptionText = details.description.trim();
    final hasDescription = descriptionText.isNotEmpty && descriptionText != '-';
    // 窄屏内容视口延伸到底边，末尾底部留白叠加底部安全区；宽屏外层已移除安全区，此处读到 0 不重复留白。
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return ListView(
      key: const PageStorageKey<String>('video-overview'),
      padding: EdgeInsets.fromLTRB(16, 16, 16, 20 + bottomInset),
      children: [
        _buildAuthorRow(theme, author),
        const SizedBox(height: 16),
        Text(video.title, style: videoTitleStyle),
        const SizedBox(height: 8),
        // 元信息：单行纯文字展示播放量，有发布时间时以圆点分隔追加。
        Text(
          '${formatVideoViews(video.views)}次播放${publishedAt == null ? '' : ' · $publishedAt'}',
          key: const ValueKey('video-overview-stats'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: AppColors.white.withValues(alpha: 0.55),
            height: 1.4,
          ),
        ),
        if (hasDescription) ...[
          _buildSectionSeparator(),
          _descriptionSection(context, theme, descriptionText),
        ],
        if (details.parts.length > 1) ...[
          _buildSectionSeparator(),
          EpisodePanel(
            details: details,
            partIndex: partIndex,
            expanded: episodesExpanded,
            onToggleExpanded: onToggleEpisodes,
            onSelectPart: onSelectPart,
          ),
        ],
        if (relatedSection case final related?) ...[
          _buildSectionSeparator(),
          related,
        ],
      ],
    );
  }
}
