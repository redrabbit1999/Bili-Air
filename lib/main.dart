import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'features/author/services/author_service.dart';
import 'features/following/feed_refresher.dart';
import 'features/following/subscriptions.dart';
import 'features/settings/playback_settings.dart';
import 'features/video_player/mini_player.dart';
import 'routing/app_router.dart';
import 'shared/bilibili_client.dart';
import 'shared/cache/memory_cache_registry.dart';
import 'shared/screen_orientation.dart';
import 'shared/window_title_bar.dart';
import 'theme/app_theme.dart';

// 应用入口，配置根组件、主题和路由，启动时判定小屏移动设备并初始化非视频页竖屏锁定。

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  await ScreenOrientation.initialize(
    view.physicalSize.shortestSide / view.devicePixelRatio,
  );
  MediaKit.ensureInitialized();
  PaintingBinding.instance.imageCache.maximumSizeBytes = 16 << 20;
  PaintingBinding.instance.imageCache.maximumSize = 60;
  WidgetsBinding.instance.addObserver(_memoryObserver);
  unawaited(PlaybackSettings().loadSpeedSteps().catchError((_) => 0));
  unawaited(PlaybackSettings().loadQuality().catchError((_) => 0));
  await WindowTitleBar.instance.initialize();
  miniPlayer.onRestore = (bvid, cid) => appRouter.push(
    Uri(path: '/video/$bvid', queryParameters: {'cid': '$cid'}).toString(),
    extra: miniPlayer.restoreExtra,
  );
  runApp(const MyApp());
  WidgetsBinding.instance.addPostFrameCallback((_) {
    feedRefresher.startBackground(subscriptions, const AuthorService());
  });
}

// 在应用不可见或系统内存紧张时释放图片纹理与接口响应缓存。
class _AppMemoryObserver with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.paused) {
      return;
    }
    PaintingBinding.instance.imageCache.clear();
    BilibiliClient.trimCache();
    MemoryCacheRegistry.trimAll();
  }

  @override
  void didHaveMemoryPressure() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    BilibiliClient.trimCache(clearAll: true);
    MemoryCacheRegistry.trimAll(clearAll: true);
  }
}

final _memoryObserver = _AppMemoryObserver();

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'Bili Air',
    debugShowCheckedModeBanner: false,
    theme: AppTheme.dark,
    routerConfig: appRouter,
    builder: (context, child) => MiniPlayerHost(
      child: WindowTitleBarFrame(child: child ?? const SizedBox()),
    ),
  );
}
