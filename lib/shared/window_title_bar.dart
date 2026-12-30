import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

// 管理 macOS 原生标题栏指标，并提供标题栏区域的拖动入口和顶部安全距离。
@immutable
class WindowTitleBarMetrics {
  const WindowTitleBarMetrics({
    required this.height,
    required this.leadingInset,
    required this.fullscreen,
  });

  static const disabled = WindowTitleBarMetrics(
    height: 0,
    leadingInset: 0,
    fullscreen: false,
  );

  final double height, leadingInset;
  final bool fullscreen;
  bool get enabled => height > 0 && !fullscreen;

  @override
  bool operator ==(Object other) =>
      other is WindowTitleBarMetrics &&
      other.height == height &&
      other.leadingInset == leadingInset &&
      other.fullscreen == fullscreen;
  @override
  int get hashCode => Object.hash(height, leadingInset, fullscreen);
}

class WindowTitleBar extends ChangeNotifier {
  WindowTitleBar._();

  static final instance = WindowTitleBar._();
  static const channelName = 'bilibili/window_title',
      _channel = MethodChannel(channelName);
  static const _metricsTimeout = Duration(milliseconds: 800);

  WindowTitleBarMetrics _metrics = WindowTitleBarMetrics.disabled;
  bool _initialized = false, _available = false;

  WindowTitleBarMetrics get metrics => _metrics;

  Future<void> initialize() async {
    if (_initialized) {
      return;
    }
    _initialized = true;
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) {
      return;
    }
    _channel.setMethodCallHandler(_handleNativeCall);
    try {
      _applyMetrics(
        await _channel
            .invokeMethod<Object?>('getMetrics')
            .timeout(_metricsTimeout),
      );
      _available = true;
    } catch (_) {
      _available = false;
    }
  }

  Future<void> refresh() => _invoke('getMetrics');
  Future<void> startDragging() => _invoke('startDragging');

  Future<void> _invoke(String method) async {
    if (!_available) {
      return;
    }
    try {
      final raw = await _channel.invokeMethod<Object?>(method);
      if (method == 'getMetrics') {
        _applyMetrics(raw);
      }
    } catch (_) {}
  }

  Future<Object?> _handleNativeCall(MethodCall call) async {
    if (call.method == 'metricsChanged') {
      _applyMetrics(call.arguments);
    }
    return null;
  }

  static double _dimension(Object? value) {
    final number = (value as num?)?.toDouble() ?? 0;
    return number.isFinite && number > 0 ? number : 0;
  }

  void _applyMetrics(Object? raw) {
    if (raw is! Map) {
      return;
    }
    final next = WindowTitleBarMetrics(
      height: _dimension(raw['height']),
      leadingInset: _dimension(raw['leadingInset']),
      fullscreen: raw['fullscreen'] == true,
    );
    if (next == _metrics) {
      return;
    }
    _metrics = next;
    notifyListeners();
  }
}

class WindowTitleBarFrame extends StatefulWidget {
  const WindowTitleBarFrame({super.key, required this.child});

  final Widget child;

  @override
  State<WindowTitleBarFrame> createState() => _WindowTitleBarFrameState();
}

class _WindowTitleBarFrameState extends State<WindowTitleBarFrame> {
  static const _resizeEdgeInset = 8.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => WindowTitleBar.instance.refresh(),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: WindowTitleBar.instance,
    builder: (context, _) {
      final titleBar = WindowTitleBar.instance, metrics = titleBar.metrics;
      final inset = metrics.enabled ? metrics.height : 0.0;
      if (inset <= 0) {
        return widget.child;
      }
      final mediaQuery = MediaQuery.of(context), padding = mediaQuery.padding;
      final dragHeight = (inset - _resizeEdgeInset).clamp(0.0, double.infinity);
      return Stack(
        fit: StackFit.expand,
        children: [
          MediaQuery(
            data: mediaQuery.copyWith(
              padding: padding.copyWith(top: padding.top + inset),
            ),
            child: widget.child,
          ),
          if (dragHeight > 0)
            Positioned(
              top: _resizeEdgeInset,
              left: _resizeEdgeInset,
              right: _resizeEdgeInset,
              height: dragHeight,
              child: RawGestureDetector(
                key: const ValueKey('window-title-drag-area'),
                behavior: HitTestBehavior.translucent,
                gestures: <Type, GestureRecognizerFactory>{
                  _TitleBarDragRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                        _TitleBarDragRecognizer
                      >(
                        () => _TitleBarDragRecognizer(debugOwner: this),
                        (instance) =>
                            instance.onStart = (_) => titleBar.startDragging(),
                      ),
                },
              ),
            ),
        ],
      );
    },
  );
}

class _TitleBarDragRecognizer extends PanGestureRecognizer {
  _TitleBarDragRecognizer({super.debugOwner});

  static const _mouseDragThreshold = 6.0;

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    final isMouse =
        pointerDeviceKind == PointerDeviceKind.mouse ||
        pointerDeviceKind == PointerDeviceKind.trackpad;
    return isMouse
        ? globalDistanceMoved.abs() > _mouseDragThreshold
        : super.hasSufficientGlobalDistanceToAccept(
            pointerDeviceKind,
            deviceTouchSlop,
          );
  }
}
