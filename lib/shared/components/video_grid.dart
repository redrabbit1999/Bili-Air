import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';

import '../../theme/app_colors.dart';
import '../popular_video.dart';
import '../video_metadata.dart';
import 'video_stats_row.dart';

// 哔哩哔哩 16:9 视频网格与卡片：支持安全区/内边距、集数与时长角标。
const double videoGridSectionSpacing = 16;

double _measureTextHeight(BuildContext context, String text, TextStyle? style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.maybeLocaleOf(context),
  )..layout();
  final height = painter.height;
  painter.dispose();
  return height;
}

const _missingCover = ColoredBox(
  color: AppColors.darkGrey,
  child: Icon(Icons.broken_image_outlined),
);

Widget _coverBadge(Color color, Widget child) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
  decoration: BoxDecoration(
    color: color,
    borderRadius: BorderRadius.circular(4),
  ),
  child: child,
);

class VideoGrid extends StatelessWidget {
  const VideoGrid({
    super.key,
    required this.videos,
    required this.onVideoTap,
    this.isNewVideo,
    this.shrinkWrap = false,
    this.physics,
    this.controller,
    this.bottomSafeArea = false,
    this.topPadding = videoGridSectionSpacing,
    this.horizontalPadding = 16,
  });

  final List<PopularVideo> videos;
  final ValueChanged<PopularVideo> onVideoTap;
  final bool Function(PopularVideo)? isNewVideo;
  final bool shrinkWrap, bottomSafeArea;
  final ScrollPhysics? physics;
  final ScrollController? controller;
  final double topPadding, horizontalPadding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final media = MediaQuery.of(context),
          textTheme = Theme.of(context).textTheme;
      const spacing = 12.0;
      final contentWidth = math.max(
        0.0,
        constraints.maxWidth - horizontalPadding * 2,
      );
      final columns = math.max(2, ((contentWidth + spacing) / 260).floor());
      final itemWidth = math.max(
        0.0,
        (contentWidth - spacing * (columns - 1)) / columns,
      );
      final coverCacheWidth = (itemWidth * media.devicePixelRatio)
          .ceil()
          .clamp(1, 640)
          .toInt();
      final titleHeight = _measureTextHeight(
        context,
        '标题\n标题',
        textTheme.bodyMedium,
      );
      final metadataHeight = _measureTextHeight(
        context,
        '作者',
        textTheme.bodyMedium?.merge(textTheme.bodySmall),
      );
      final statsHeight = math.max(metadataHeight, 16.0);
      final infoHeight = 22 + titleHeight + metadataHeight + statsHeight;
      final bottomPadding =
          16.0 + (bottomSafeArea ? media.padding.bottom : 0.0);
      final entries = [
        for (final video in videos) (video: video, activeCover: video.cover),
      ];
      return GridView.builder(
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          topPadding,
          horizontalPadding,
          bottomPadding,
        ),
        controller: controller,
        shrinkWrap: shrinkWrap,
        physics: shrinkWrap ? const NeverScrollableScrollPhysics() : physics,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: spacing,
          mainAxisSpacing: spacing,
          mainAxisExtent: itemWidth * 9 / 16 + infoHeight,
        ),
        itemCount: entries.length,
        itemBuilder: (context, index) => _buildCard(
          context,
          entries[index].video,
          entries[index].activeCover,
          titleHeight,
          coverCacheWidth,
        ),
      );
    },
  );

  Widget _buildCard(
    BuildContext context,
    PopularVideo video,
    String activeCover,
    double titleHeight,
    int coverCacheWidth,
  ) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final duration = video.durationSeconds, episodeCount = video.episodeCount;
    final hasEpisodeBadge = episodeCount != null && episodeCount > 1;
    final badgeTextStyle = theme.textTheme.labelSmall?.copyWith(
      color: Colors.white,
    );
    final badgeColor = Colors.black.withValues(alpha: 0.7);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 16 / 9,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (activeCover.isEmpty)
                  _missingCover
                else
                  CachedNetworkImage(
                    imageUrl: activeCover,
                    fit: BoxFit.cover,
                    memCacheWidth: coverCacheWidth,
                    fadeInDuration: Duration.zero,
                    fadeOutDuration: Duration.zero,
                    placeholderFadeInDuration: Duration.zero,
                    httpHeaders: const {'Referer': 'https://www.bilibili.com/'},
                    placeholder: (context, url) =>
                        const ColoredBox(color: AppColors.darkGrey),
                    errorWidget: (context, url, error) => _missingCover,
                  ),
                if (isNewVideo?.call(video) ?? false)
                  Positioned(
                    top: 8,
                    left: 8,
                    child: _coverBadge(
                      colors.primaryContainer,
                      Text(
                        '新视频',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                    ),
                  ),
                if (hasEpisodeBadge)
                  Positioned(
                    right: 8,
                    bottom: 8,
                    child: Semantics(
                      label: '共 $episodeCount 集',
                      excludeSemantics: true,
                      child: _coverBadge(
                        badgeColor,
                        Text('$episodeCount集', style: badgeTextStyle),
                      ),
                    ),
                  ),
                if (duration != null && duration >= 0)
                  Positioned(
                    left: hasEpisodeBadge ? 8 : null,
                    right: hasEpisodeBadge ? null : 8,
                    bottom: 8,
                    child: _coverBadge(
                      badgeColor,
                      Text(
                        formatClockDuration(duration),
                        style: badgeTextStyle,
                      ),
                    ),
                  ),
                // 点击反馈层置于封面之上并由外层 ClipRRect 裁切圆角，避免被不透明封面图遮挡。
                Positioned.fill(
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(onTap: () => onVideoTap(video)),
                  ),
                ),
              ],
            ),
          ),
        ),
        // 信息区仅响应点击，不产生水波纹/高亮；与封面区域紧密相接无不可点击空隙。
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onVideoTap(video),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, 6, 0, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: titleHeight,
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: Text(
                      video.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  video.author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 4),
                VideoStatsRow(
                  views: video.views,
                  publishedAt: video.publishedAt,
                  relativeTime: true,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
