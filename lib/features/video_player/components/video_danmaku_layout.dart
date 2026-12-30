part of 'video_danmaku_tab.dart';

// 弹幕行布局与跟随滚动：贪心排布弹幕行、计算行前缀偏移，并提供自定义平滑跟随的 ScrollController、ScrollPosition 与 ScrollActivity。

enum _DanmakuRowKind { header, items }

class _DanmakuRow {
  const _DanmakuRow({
    required this.kind,
    required this.start,
    required this.end,
    required this.height,
    required this.items,
  });

  final _DanmakuRowKind kind;
  final Duration start;
  final Duration end;
  final double height;
  final List<DanmakuItem> items;
}

List<_DanmakuRow> _packDanmakuRows(
  List<DanmakuBucket> buckets,
  double usableWidth,
) {
  final rows = <_DanmakuRow>[];
  for (final bucket in buckets) {
    final items = bucket.items;
    if (items.isEmpty) continue;
    rows.add(
      _DanmakuRow(
        kind: _DanmakuRowKind.header,
        start: bucket.start,
        end: bucket.start,
        height: rows.isEmpty ? _firstHeaderHeight : _headerHeight,
        items: const [],
      ),
    );

    final lines = <List<DanmakuItem>>[];
    var currentLine = <DanmakuItem>[];
    var currentWidth = 0.0;
    for (final item in items) {
      final itemWidth = _estimateDanmakuWidth(item.text);
      if (currentLine.isNotEmpty &&
          currentWidth + _itemSpacing + itemWidth <= usableWidth) {
        currentLine.add(item);
        currentWidth += _itemSpacing + itemWidth;
      } else {
        if (currentLine.isNotEmpty) lines.add(currentLine);
        currentLine = <DanmakuItem>[item];
        currentWidth = itemWidth;
      }
    }
    if (currentLine.isNotEmpty) lines.add(currentLine);

    final rowCount = lines.length;
    final startMicros = bucket.start.inMicroseconds;
    final endMicros = bucket.end.inMicroseconds;
    final spanMicros = math.max(0, endMicros - startMicros);
    for (var i = 0; i < rowCount; i++) {
      final Duration lineStart;
      final Duration lineEnd;
      if (rowCount == 1) {
        lineStart = bucket.start;
        lineEnd = bucket.end;
      } else {
        lineStart = Duration(
          microseconds: startMicros + (spanMicros * i / rowCount).round(),
        );
        lineEnd = i == rowCount - 1
            ? bucket.end
            : Duration(
                microseconds:
                    startMicros + (spanMicros * (i + 1) / rowCount).round(),
              );
      }
      rows.add(
        _DanmakuRow(
          kind: _DanmakuRowKind.items,
          start: lineStart,
          end: lineEnd,
          height: _rowHeight,
          items: List<DanmakuItem>.unmodifiable(lines[i]),
        ),
      );
    }
  }
  return List<_DanmakuRow>.unmodifiable(rows);
}

double _estimateDanmakuWidth(String text) {
  const latinWidth = AppTheme.bodySize * 0.56;
  const wideWidth = AppTheme.bodySize * 1.02;
  var width = 0.0;
  for (final codeUnit in text.codeUnits) {
    width += codeUnit < 0x2E80 ? latinWidth : wideWidth;
  }
  return width * 1.06;
}

List<double> _buildPrefixOffsets(List<_DanmakuRow> rows) {
  final prefix = List<double>.filled(rows.length + 1, 0.0);
  prefix[0] = _topPadding;
  for (var i = 0; i < rows.length; i++) {
    prefix[i + 1] = prefix[i] + rows[i].height;
  }
  return prefix;
}

class _FollowScrollController extends ScrollController {
  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    return _FollowScrollPosition(
      physics: physics,
      context: context,
      initialPixels: initialScrollOffset,
      keepScrollOffset: keepScrollOffset,
      oldPosition: oldPosition,
      debugLabel: debugLabel,
    );
  }
}

class _FollowScrollPosition extends ScrollPositionWithSingleContext {
  _FollowScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.keepScrollOffset,
    super.oldPosition,
    super.debugLabel,
  });

  bool _programmaticUpdate = false;

  bool get isProgrammaticUpdate => _programmaticUpdate;

  void startSmoothFollow({
    required TickerProvider vsync,
    required double Function() readTargetOffset,
    required double tauSeconds,
  }) {
    if (activity is _SmoothFollowScrollActivity) return;
    beginActivity(
      _SmoothFollowScrollActivity(
        delegate: this,
        vsync: vsync,
        readTargetOffset: readTargetOffset,
        tauSeconds: tauSeconds,
      ),
    );
  }

  void applyFollowPixels(double value) {
    if (activity is! _SmoothFollowScrollActivity) return;
    _programmaticUpdate = true;
    try {
      setPixels(value);
    } finally {
      _programmaticUpdate = false;
    }
  }
}

class _SmoothFollowScrollActivity extends ScrollActivity {
  _SmoothFollowScrollActivity({
    required ScrollActivityDelegate delegate,
    required TickerProvider vsync,
    required this._readTargetOffset,
    required this._tauSeconds,
  }) : super(delegate) {
    _ticker = vsync.createTicker(_handleTick);
    _ticker.start();
  }

  final double Function() _readTargetOffset;
  final double _tauSeconds;
  late final Ticker _ticker;
  Duration? _lastElapsed;
  bool _disposed = false;

  @override
  bool get isScrolling => true;

  @override
  double get velocity => 0.0;

  @override
  bool get shouldIgnorePointer => false;

  void _handleTick(Duration elapsed) {
    if (_disposed) return;
    final last = _lastElapsed;
    final double dt;
    if (last == null) {
      dt = 1 / 60;
    } else {
      final raw = (elapsed - last).inMicroseconds / 1e6;
      dt = raw.clamp(0.0, _maxFrameDtSeconds).toDouble();
    }
    _lastElapsed = elapsed;

    final position = delegate;
    if (position is! _FollowScrollPosition) {
      delegate.goIdle();
      return;
    }
    final target = _readTargetOffset();
    final current = position.pixels;
    final maxExtent = position.maxScrollExtent;
    final clampedTarget = target.clamp(0.0, maxExtent).toDouble();
    final diff = target - current;
    if (diff.abs() <= _snapEpsilon) {
      if ((clampedTarget - current).abs() > 0.01) {
        position.applyFollowPixels(clampedTarget);
      }
      _stopTicker();
      delegate.goIdle();
      return;
    }
    final alpha = 1.0 - math.exp(-dt / _tauSeconds);
    final next = (current + diff * alpha).clamp(0.0, maxExtent).toDouble();
    position.applyFollowPixels(next);
  }

  void _stopTicker() {
    if (_ticker.isActive) _ticker.stop();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _stopTicker();
    _ticker.dispose();
    super.dispose();
  }
}
