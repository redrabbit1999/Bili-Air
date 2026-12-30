import 'package:material_ui/material_ui.dart';

import '../../../errors/app_error.dart';
import '../../../shared/components/error_message.dart';
import '../../../shared/components/video_grid.dart';
import '../../../shared/popular_video.dart';

// 展示服务层已过滤的相关视频：作为宽窄屏共用的连续信息面板末尾内嵌区块，带「相关视频」分区标题、不持有滚动容器（由外层信息面板独占滚动），保留加载、重试、空态、点击回调并使用随内容自然撑高、无横向边距的自适应网格。

class RelatedVideosView extends StatelessWidget {
  const RelatedVideosView({
    super.key,
    required this.future,
    required this.onRetry,
    required this.onVideoTap,
  });

  final Future<List<PopularVideo>> future;
  final VoidCallback onRetry;
  final ValueChanged<PopularVideo> onVideoTap;

  Widget _error(Object? error) => ErrorMessage(
    message: AppError.from(error).message('相关视频加载失败'),
    onRetry: onRetry,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            '相关视频',
            key: const ValueKey('related-videos-section-title'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        FutureBuilder<List<PopularVideo>>(future: future, builder: _buildBody),
      ],
    );
  }

  Widget _buildBody(
    BuildContext context,
    AsyncSnapshot<List<PopularVideo>> snapshot,
  ) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const SizedBox(
        height: 96,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (snapshot.hasError || !snapshot.hasData) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: _error(snapshot.error),
      );
    }
    final videos = snapshot.data!;
    if (videos.isEmpty) {
      return const SizedBox(height: 72, child: Center(child: Text('暂无相关视频')));
    }
    return VideoGrid(
      videos: videos,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      bottomSafeArea: false,
      topPadding: 12,
      horizontalPadding: 0,
      onVideoTap: onVideoTap,
    );
  }
}
