import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../../../errors/app_error.dart';
import '../../../shared/components/error_message.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_theme.dart';
import '../services/danmaku_service.dart';

part 'video_danmaku_layout.dart';
part 'video_danmaku_widgets.dart';

// 播放器弹幕标签页：按真实可用宽度预估字符宽度并贪心预排单行，以 itemExtentBuilder 提供精确恒定行高与稳定滚动范围，配合自定义平滑跟随 ScrollActivity 贴合播放进度，支持手动滚动后一键回到当前进度，不提供点击跳转。

const double _topPadding = 10.0;
const double _horizontalPadding = 12.0;
const double _bottomControlsPadding = 68.0;
const double _followAlignment = 0.35;
const double _followTauSeconds = 0.48;
const Duration _seekJumpDuration = Duration(milliseconds: 360);
const Curve _seekJumpCurve = Curves.easeOutCubic;
const double _snapEpsilon = 0.4;
const double _maxFrameDtSeconds = 0.064;
const double _itemSpacing = 10.0;
const double _rowHeight = 24.0;
const double _firstHeaderHeight = 22.0;
const double _headerHeight = 32.0;
const double _repackWidthThreshold = 12.0;

class VideoDanmakuTab extends StatefulWidget {
  const VideoDanmakuTab({
    super.key,
    required this.cid,
    required this.positionListenable,
    this.service = bilibiliDanmakuService,
    this.onCountChanged,
    this.bucketWindow = const Duration(seconds: 5),
  });

  final int cid;
  final ValueListenable<Duration> positionListenable;
  final DanmakuService service;
  final ValueChanged<int?>? onCountChanged;
  final Duration bucketWindow;

  @override
  State<VideoDanmakuTab> createState() => _VideoDanmakuTabState();
}

class _VideoDanmakuTabState extends State<VideoDanmakuTab>
    with TickerProviderStateMixin {
  final _FollowScrollController _scrollController = _FollowScrollController();
  List<DanmakuBucket> _buckets = const [];
  List<_DanmakuRow> _rows = const [];
  List<double> _prefixOffsets = const [_topPadding];
  double? _lastPackedWidth;
  bool _autoFollow = true;
  bool _loading = true;
  Object? _error;
  int _loadGeneration = 0;
  int _scrollRequest = 0;
  bool _isSeekAnimating = false;

  @override
  void initState() {
    super.initState();
    widget.positionListenable.addListener(_handlePositionChanged);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant VideoDanmakuTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.positionListenable != widget.positionListenable) {
      oldWidget.positionListenable.removeListener(_handlePositionChanged);
      widget.positionListenable.addListener(_handlePositionChanged);
      _handlePositionChanged();
    }
    if (oldWidget.cid != widget.cid ||
        oldWidget.service != widget.service ||
        oldWidget.bucketWindow != widget.bucketWindow) {
      _resetFollowState();
      _autoFollow = true;
      _buckets = const [];
      _rows = const [];
      _prefixOffsets = const [_topPadding];
      _lastPackedWidth = null;
      widget.onCountChanged?.call(null);
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _loadGeneration++;
    _scrollRequest++;
    widget.positionListenable.removeListener(_handlePositionChanged);
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    _resetFollowState();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await widget.service.fetchDanmaku(widget.cid);
      if (!mounted || generation != _loadGeneration) return;
      final buckets = groupDanmakuByWindow(items, window: widget.bucketWindow);
      _resetFollowState();
      setState(() {
        _buckets = buckets;
        _rows = const [];
        _prefixOffsets = const [_topPadding];
        _lastPackedWidth = null;
        _loading = false;
        _error = null;
      });
      widget.onCountChanged?.call(items.length);
    } catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      AppError.from(error).log('获取弹幕');
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  void _resetFollowState() {
    _scrollRequest++;
    _isSeekAnimating = false;
  }

  double _readFollowTarget() =>
      _computeTargetOffset(widget.positionListenable.value);

  double _seekThreshold(double viewport) => math.max(360.0, viewport * 0.9);

  double _computeTargetOffset(Duration position) {
    if (!_scrollController.hasClients || _rows.isEmpty) return 0.0;
    final positionObj = _scrollController.position;
    final maxExtent = positionObj.maxScrollExtent;
    final viewport = positionObj.viewportDimension;
    if (maxExtent <= 0) return 0.0;
    if (position < _rows.first.start) return 0.0;

    var low = 0;
    var high = _rows.length - 1;
    while (low < high) {
      final mid = (low + high + 1) >> 1;
      if (_rows[mid].start <= position) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    final row = _rows[low];
    final double contentY;
    if (row.kind == _DanmakuRowKind.header) {
      contentY = _prefixOffsets[low];
    } else {
      final span = row.end.inMicroseconds - row.start.inMicroseconds;
      final elapsed = position.inMicroseconds - row.start.inMicroseconds;
      final fraction = span > 0
          ? (elapsed / span).clamp(0.0, 1.0).toDouble()
          : 1.0;
      contentY =
          _prefixOffsets[low] +
          (_prefixOffsets[low + 1] - _prefixOffsets[low]) * fraction;
    }
    final target = contentY - viewport * _followAlignment;
    return target.clamp(0.0, maxExtent).toDouble();
  }

  void _scheduleInitialFollow() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _followToLatest());
  }

  void _handlePositionChanged() => _followToLatest();

  void _followToLatest() {
    if (!mounted ||
        !_autoFollow ||
        _isSeekAnimating ||
        _rows.isEmpty ||
        !_scrollController.hasClients) {
      return;
    }
    final target = _readFollowTarget();
    final distance = (target - _scrollController.position.pixels).abs();
    if (distance <= _snapEpsilon) return;
    final viewport = _scrollController.position.viewportDimension;
    if (distance > _seekThreshold(viewport)) {
      unawaited(_animateSeekTo(target));
      return;
    }
    _startSmoothFollow();
  }

  void _startSmoothFollow() {
    if (!mounted ||
        !_autoFollow ||
        _isSeekAnimating ||
        _rows.isEmpty ||
        !_scrollController.hasClients) {
      return;
    }
    final position = _scrollController.position;
    if (position is _FollowScrollPosition) {
      position.startSmoothFollow(
        vsync: this,
        readTargetOffset: _readFollowTarget,
        tauSeconds: _followTauSeconds,
      );
    }
  }

  Future<void> _animateSeekTo(double target) async {
    if (!mounted || !_scrollController.hasClients) return;
    final request = ++_scrollRequest;
    _isSeekAnimating = true;
    final maxExtent = _scrollController.position.maxScrollExtent;
    final clamped = target.clamp(0.0, maxExtent).toDouble();
    try {
      await _scrollController.animateTo(
        clamped,
        duration: _seekJumpDuration,
        curve: _seekJumpCurve,
      );
    } finally {
      if (mounted && request == _scrollRequest) {
        _isSeekAnimating = false;
        if (_autoFollow && _rows.isNotEmpty && _scrollController.hasClients) {
          final latestTarget = _readFollowTarget();
          if ((latestTarget - _scrollController.offset).abs() > _snapEpsilon) {
            _startSmoothFollow();
          }
        }
      }
    }
  }

  void _resumeAutoFollow() {
    if (_buckets.isEmpty) return;
    setState(() => _autoFollow = true);
    WidgetsBinding.instance.addPostFrameCallback((_) => _followToLatest());
  }

  bool get _isProgrammaticScroll {
    if (_isSeekAnimating) return true;
    if (!_scrollController.hasClients) return false;
    final position = _scrollController.position;
    return position is _FollowScrollPosition && position.isProgrammaticUpdate;
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    final isDragStart =
        notification is ScrollStartNotification &&
        notification.dragDetails != null;
    final isUserScroll =
        !_isProgrammaticScroll &&
        notification is UserScrollNotification &&
        notification.direction != ScrollDirection.idle;
    if (isDragStart || isUserScroll) {
      _scrollRequest++;
      _isSeekAnimating = false;
      if (_autoFollow) setState(() => _autoFollow = false);
    }
    return false;
  }

  Widget _buildContent(BuildContext context, double bottomInset) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final error = _error;
    if (error != null) {
      return Center(
        child: ErrorMessage(
          message: AppError.from(error).message('弹幕加载失败'),
          onRetry: () => unawaited(_load()),
        ),
      );
    }
    if (_buckets.isEmpty) {
      return const Center(
        child: Text(
          '暂无弹幕',
          style: TextStyle(
            fontSize: AppTheme.bodySize,
            color: AppColors.secondaryText,
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final usableWidth = math.max(
          120.0,
          constraints.maxWidth - _horizontalPadding * 2,
        );
        final lastPackedWidth = _lastPackedWidth;
        if (lastPackedWidth == null ||
            (usableWidth - lastPackedWidth).abs() >= _repackWidthThreshold) {
          final rows = _packDanmakuRows(_buckets, usableWidth);
          _rows = rows;
          _prefixOffsets = _buildPrefixOffsets(rows);
          _lastPackedWidth = usableWidth;
          _scheduleInitialFollow();
        }
        return NotificationListener<ScrollNotification>(
          onNotification: _handleScrollNotification,
          child: ListView.builder(
            controller: _scrollController,
            padding: EdgeInsets.fromLTRB(
              _horizontalPadding,
              _topPadding,
              _horizontalPadding,
              bottomInset + _bottomControlsPadding,
            ),
            itemCount: _rows.length,
            itemExtentBuilder: (index, _) => _rows[index].height,
            itemBuilder: (context, index) => _DanmakuRowView(row: _rows[index]),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Stack(
      fit: StackFit.expand,
      children: [
        _buildContent(context, bottomInset),
        if (_rows.isNotEmpty)
          Positioned(
            right: 12,
            bottom: bottomInset + 12,
            child: _FollowCurrentButton(
              visible: !_autoFollow,
              onTap: _resumeAutoFollow,
            ),
          ),
      ],
    );
  }
}
