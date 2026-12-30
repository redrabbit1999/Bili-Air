import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/components/error_message.dart';
import '../../../shared/components/paged_scroll.dart';
import '../../../shared/components/video_grid.dart';
import '../../../theme/app_colors.dart';
import '../../author/services/author_service.dart';
import '../feed_refresher.dart';
import '../subscriptions.dart';

// 展示订阅动态，处理刷新、加载和错误状态。
class FollowingPage extends StatefulWidget {
  const FollowingPage({super.key});
  @override
  State<FollowingPage> createState() => _FollowingPageState();
}

class _FollowingPageState extends State<FollowingPage> {
  bool _reloadPending = false;
  Future<void>? _restoring;

  @override
  void initState() {
    super.initState();
    subscriptions.addListener(_subscriptionChanged);
    _restore();
  }

  @override
  void dispose() {
    subscriptions.removeListener(_subscriptionChanged);
    super.dispose();
  }

  void _subscriptionChanged() {
    if (feedRefresher.isRefreshing || _restoring != null) {
      _reloadPending = true;
    } else {
      _restore();
    }
  }

  Future<void> _restore() => _restoring ??= (() async {
    do {
      _reloadPending = false;
      await feedRefresher.loadCached(subscriptions);
    } while (mounted && _reloadPending && !feedRefresher.isRefreshing);
  })().whenComplete(() => _restoring = null);
  Future<void> _reload({bool force = false}) async {
    await _restore();
    if (!mounted) return;
    await feedRefresher.refresh(
      subscriptions,
      const AuthorService(),
      force: force,
    );
    if (mounted && _reloadPending) {
      _reloadPending = false;
      await _restore();
    }
  }

  Widget _emptyView(FeedState feed) {
    if (feed.loading) {
      return const Center(
        child: Text(
          '正在更新订阅…',
          style: TextStyle(color: AppColors.secondaryText),
        ),
      );
    }
    if (feed.failed) {
      return ErrorMessage(
        message: '订阅视频加载失败',
        onRetry: () => _reload(force: true),
      );
    }
    if (feed.authors.isEmpty) {
      return PagedEmptyState(
        icon: Icons.people_outline,
        title: '暂无订阅',
        subtitle: '前往视频作者页订阅吧',
        actionLabel: '去发现',
        onAction: () => context.go('/popular'),
      );
    }
    return PagedEmptyState(
      icon: Icons.video_library_outlined,
      title: '暂无缓存的视频',
      subtitle: '等待更新或下拉刷新',
      actionLabel: '刷新',
      onAction: () => _reload(force: true),
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: ListenableBuilder(
      listenable: feedRefresher,
      builder: (context, _) {
        final feed = feedRefresher.state;
        return ScrollConfiguration(
          behavior: mouseDragScrollBehavior,
          child: RefreshIndicator(
            onRefresh: () => _reload(force: true),
            child: feed.videos.isNotEmpty
                ? VideoGrid(
                    videos: feed.videos,
                    bottomSafeArea: true,
                    physics: const AlwaysScrollableScrollPhysics(),
                    isNewVideo: (video) =>
                        feedRefresher.isNewVideo(video.bvid),
                    onVideoTap: (video) {
                      feedRefresher.markVideoViewed(video.bvid);
                      context.push('/video/${video.bvid}', extra: video);
                    },
                  )
                : _emptyView(feed),
          ),
        );
      },
    ),
  );
}
