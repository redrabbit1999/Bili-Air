import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../errors/app_error.dart';

// 统一管理屏幕方向策略：小屏移动设备上非视频页锁定竖屏、视频页放行给播放器，串行执行并忽略竖屏锁定期间播放器迟到的方向释放请求。

class ScreenOrientation {
  ScreenOrientation._();
  static const double _compactShortestSide = 600;
  static const _portraitOnly = [DeviceOrientation.portraitUp];
  static bool _enabled = false, _portraitRequired = true;
  static Future<void> _queue = Future<void>.value();
  static Future<void> initialize(double shortestSide) async {
    _enabled =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android) &&
        shortestSide > 0 &&
        shortestSide < _compactShortestSide;
    if (!_enabled) return;
    _portraitRequired = true;
    await _enqueue(() => SystemChrome.setPreferredOrientations(_portraitOnly));
  }

  static void setTopRouteRequiresPortrait(bool required) {
    if (!_enabled || _portraitRequired == required) return;
    _portraitRequired = required;
    final orientations = required ? _portraitOnly : const <DeviceOrientation>[];
    _enqueue(() => SystemChrome.setPreferredOrientations(orientations));
  }

  static Future<void> setPlayerOrientations(
    List<DeviceOrientation> orientations,
  ) => _enqueue(() async {
    if (_enabled && _portraitRequired) return;
    await SystemChrome.setPreferredOrientations(orientations);
  });
  static Future<void> _enqueue(Future<void> Function() action) {
    final next = _queue.then((_) async {
      try {
        await action();
      } catch (error) {
        AppError.from(error).log('切换屏幕方向');
      }
    });
    _queue = next;
    return next;
  }
}
