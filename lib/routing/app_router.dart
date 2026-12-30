// 配置页面路由、滑动切换及页面传参，并同步根导航栈顶屏幕方向策略。
import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../features/author/pages/author_page.dart';
import '../features/following/feed_refresher.dart';
import '../features/following/pages/following_page.dart';
import '../features/following/pages/subscription_list_page.dart';
import '../features/following/subscriptions.dart';
import '../features/history/pages/history_page.dart';
import '../features/history/playback_history.dart';
import '../features/popular/pages/popular_page.dart';
import '../features/search/pages/search_page.dart';
import '../features/settings/pages/settings_page.dart';
import '../features/video_player/pages/video_page.dart';
import '../features/video_player/playback_queue.dart';
import '../features/video_player/services/bilibili_video_service.dart';
import '../shared/author.dart';
import '../shared/components/home_navigation_bar.dart';
import '../shared/components/paged_scroll.dart';
import '../shared/components/swipe_page_physics.dart';
import '../shared/screen_orientation.dart';
import '../shared/window_title_bar.dart';

const _bilibiliPaths = ['/following', '/popular'];
const _videoRouteName = 'video';
String _selectedPath = '/popular';

final appRouter = GoRouter(
  initialLocation: '/popular',
  observers: [_ScreenOrientationObserver()],
  routes: [
    GoRoute(path: '/', redirect: (context, state) => '/popular'),
    GoRoute(
      path: '/video/:bvid',
      name: _videoRouteName,
      builder: (context, state) {
        // 旧入口直接把视频模型作为 extra，作者页“全部播放”额外携带连播队列。
        final extra = VideoRouteExtra.from(state.extra),
            bvid = state.pathParameters['bvid']!;
        return VideoPage(
          bvid: bvid,
          initialCid: int.tryParse(state.uri.queryParameters['cid'] ?? ''),
          // 关闭视频时沿真实路由栈回到上一页，没有上一页才回主标签页。
          onClose: () =>
              context.canPop() ? context.pop() : context.go(_selectedPath),
          service: bilibiliVideoService,
          history: playbackHistory,
          initialVideo: extra.video,
          queue: extra.queue,
        );
      },
    ),
    _pageRoute('/search', (_) => const SearchPage()),
    _pageRoute('/history', (_) => const HistoryPage()),
    _pageRoute('/settings', (_) => const SettingsPage()),
    _pageRoute(
      '/subscriptions',
      (state) => SubscriptionListPage(
        store: _extra<Subscriptions>(state.extra) ?? subscriptions,
      ),
    ),
    _pageRoute('/author/:id', (state) {
      final id = _parseId(state.pathParameters['id']!);
      if (id == null) {
        return Scaffold(
          appBar: AppBar(),
          body: const Center(child: Text('作者标识无效')),
        );
      }
      return AuthorPage(id: id, initialAuthor: _extra<Author>(state.extra));
    }),
    StatefulShellRoute(
      builder: (context, state, navigationShell) {
        _selectedPath = _bilibiliPaths[navigationShell.currentIndex];
        return Scaffold(body: navigationShell);
      },
      navigatorContainerBuilder: (context, navigationShell, children) =>
          _SwipeNavigation(
            navigationShell: navigationShell,
            children: children,
          ),
      branches: [
        _shellBranch(_bilibiliPaths[0], const FollowingPage()),
        _shellBranch(_bilibiliPaths[1], const PopularPage()),
      ],
    ),
  ],
);

GoRoute _pageRoute(String path, Widget Function(GoRouterState) build) =>
    GoRoute(path: path, builder: (context, state) => build(state));

StatefulShellBranch _shellBranch(String path, Widget page) =>
    StatefulShellBranch(
      preload: true,
      routes: [GoRoute(path: path, builder: (context, state) => page)],
    );

T? _extra<T>(Object? extra) => extra is T ? extra : null;

int? _parseId(String raw) => switch (int.tryParse(raw)) {
  final id? when id > 0 => id,
  _ => null,
};

class _SwipeNavigation extends StatefulWidget {
  const _SwipeNavigation({
    required this.navigationShell,
    required this.children,
  });

  final StatefulNavigationShell navigationShell;
  final List<Widget> children;

  @override
  State<_SwipeNavigation> createState() => _SwipeNavigationState();
}

class _SwipeNavigationState extends State<_SwipeNavigation> {
  late int _dragStartIndex = widget.navigationShell.currentIndex;
  late final _controller = PageController(initialPage: _dragStartIndex);
  int? _pageChangeIndex;
  int get _index => widget.navigationShell.currentIndex;

  @override
  void initState() {
    super.initState();
    feedRefresher.setFollowingTabVisible(_index == 0);
  }

  @override
  void didUpdateWidget(covariant _SwipeNavigation oldWidget) {
    super.didUpdateWidget(oldWidget);
    final index = _index;
    if (index == oldWidget.navigationShell.currentIndex) {
      return;
    }
    feedRefresher.setFollowingTabVisible(index == 0);
    if (_pageChangeIndex == index) {
      _pageChangeIndex = null;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _controller.hasClients && _index == index) {
        _controller.jumpToPage(index);
      }
    });
  }

  @override
  void dispose() {
    feedRefresher.setFollowingTabVisible(false);
    _controller.dispose();
    super.dispose();
  }

  bool _onScrollStart(ScrollStartNotification notification) {
    if (notification.depth == 0 && notification.dragDetails != null) {
      _dragStartIndex = _index;
    }
    return false;
  }

  Widget _buildPages() => PageView(
    controller: _controller,
    pageSnapping: false,
    physics: SwipePagePhysics(
      startIndex: () => _dragStartIndex,
      pageCount: widget.children.length,
    ),
    onPageChanged: (index) {
      if (index == _index) {
        return;
      }
      feedRefresher.setFollowingTabVisible(index == 0);
      _pageChangeIndex = index;
      widget.navigationShell.goBranch(index);
    },
    children: widget.children,
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: WindowTitleBar.instance,
    builder: (context, _) =>
        _buildShell(context, WindowTitleBar.instance.metrics),
  );

  Widget _buildShell(BuildContext context, WindowTitleBarMetrics metrics) {
    final navigation = ListenableBuilder(
      listenable: feedRefresher,
      builder: (context, _) => HomeNavigationBar(
        selectedIndex: _index,
        actions: [
          if (_index != 0)
            IconButton(
              onPressed: () => context.push('/search'),
              tooltip: '搜索视频',
              icon: const Icon(Icons.search),
            ),
          buildHomeSettingsAction(context),
        ],
        pageController: _controller,
        titleBarMetrics: metrics.enabled ? metrics : null,
        showSubscriptionBadge: feedRefresher.hasUnseenUpdate,
      ),
    );
    return Column(
      children: [
        metrics.enabled
            ? navigation
            : SafeArea(bottom: false, child: navigation),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            child: NotificationListener<ScrollStartNotification>(
              onNotification: _onScrollStart,
              child: _buildPages(),
            ),
          ),
        ),
      ],
    );
  }
}

class _ScreenOrientationObserver extends NavigatorObserver {
  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    super.didChangeTop(topRoute, previousTopRoute);
    ScreenOrientation.setTopRouteRequiresPortrait(
      topRoute.settings.name != _videoRouteName,
    );
  }
}
