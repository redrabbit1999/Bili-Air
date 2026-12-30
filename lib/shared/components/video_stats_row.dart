import 'package:material_ui/material_ui.dart';

import '../../theme/app_colors.dart';
import '../video_metadata.dart';

// 在视频卡片中展示播放量和发布时间。

class VideoStatsRow extends StatelessWidget {
  const VideoStatsRow({
    super.key,
    required this.views,
    required this.publishedAt,
    this.relativeTime = false,
  });

  final int views;
  final int publishedAt;
  final bool relativeTime;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: AppColors.secondaryText);
    final time = relativeTime
        ? formatVideoRelativeTime(publishedAt)
        : formatVideoPublishedAt(publishedAt);
    return Row(
      children: [
        const Icon(
          Icons.play_circle_outline_rounded,
          size: 16,
          color: AppColors.secondaryText,
        ),
        const SizedBox(width: 4),
        Text(formatVideoViews(views), maxLines: 1, style: style),
        if (time != null) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              time,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: style,
            ),
          ),
        ],
      ],
    );
  }
}
