import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/components/swipe_page_physics.dart';
import '../../../shared/video_metadata.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_theme.dart';

// 视频详情面板共用的「简介 / 评论 / 弹幕」标签栏与可横向滑动切换的分页内容，展示可选计数并保持各页滚动与加载状态。

class VideoDetailTabs extends StatefulWidget {
  const VideoDetailTabs({
    super.key,
    required this.selectedIndex,
    required this.onSelectedIndexChanged,
    required this.overview,
    required this.comments,
    required this.danmaku,
    this.commentCount,
    this.danmakuCount,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelectedIndexChanged;
  final Widget overview, comments, danmaku;
  final int? commentCount, danmakuCount;

  @override
  State<VideoDetailTabs> createState() => _VideoDetailTabsState();
}

class _VideoDetailTabsState extends State<VideoDetailTabs> {
  static const _labels = ['简介', '评论', '弹幕'];
  static const _tabCount = 3, _barHeight = 40.0, _horizontalPadding = 16.0;
  static const _tabWidth = 72.0, _indicatorWidth = 20.0, _indicatorHeight = 2.0;
  static final _dragDevices = PointerDeviceKind.values.toSet()
    ..remove(PointerDeviceKind.unknown);
  static final _overlayColor = WidgetStateProperty.resolveWith<Color?>((
    states,
  ) {
    if (states.contains(WidgetState.pressed)) {
      return AppColors.white.withValues(alpha: 0.12);
    }
    if (states.contains(WidgetState.hovered) ||
        states.contains(WidgetState.focused)) {
      return AppColors.white.withValues(alpha: 0.06);
    }
    return Colors.transparent;
  });

  late final PageController _pageController;
  int _dragStartIndex = 0;
  // 程序化翻页目标：忽略动画途经中间页触发的 onPageChanged。
  int? _programmaticTarget, _reportedIndex;

  int _clampIndex(int index) => index.clamp(0, _tabCount - 1).toInt();

  @override
  void initState() {
    super.initState();
    final initial = _clampIndex(widget.selectedIndex);
    _dragStartIndex = initial;
    _pageController = PageController(initialPage: initial);
  }

  @override
  void didUpdateWidget(covariant VideoDetailTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedIndex == widget.selectedIndex) return;
    final reported = _reportedIndex;
    _reportedIndex = null;
    // 滑动已经通过 onPageChanged 通知外部，不再反向打断回弹动画。
    if (reported == widget.selectedIndex) return;
    if (!_pageController.hasClients) return;
    final target = _clampIndex(widget.selectedIndex);
    final current = _pageController.page ?? target.toDouble();
    if ((current - target).abs() <= 0.001) return;
    _programmaticTarget = target;
    _pageController
        .animateToPage(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        )
        .whenComplete(() {
          if (_programmaticTarget == target) _programmaticTarget = null;
        });
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  String? _countLabel(int? count) =>
      count != null && count > 0 ? formatCountCn(count) : null;

  void _handleTabTap(int index) {
    if (index == _clampIndex(widget.selectedIndex)) return;
    widget.onSelectedIndexChanged(index);
  }

  void _handlePageChanged(int index) {
    if (_programmaticTarget != null) return;
    _reportedIndex = index;
    widget.onSelectedIndexChanged(index);
  }

  bool _handleScrollStart(ScrollStartNotification notification) {
    if (notification.depth == 0) {
      if (notification.dragDetails != null) _programmaticTarget = null;
      _dragStartIndex =
          (_pageController.page ?? widget.selectedIndex.toDouble())
              .round()
              .clamp(0, _tabCount - 1)
              .toInt();
    }
    return false;
  }

  double _currentPage() {
    if (!_pageController.hasClients) {
      return _clampIndex(widget.selectedIndex).toDouble();
    }
    final page = _pageController.page ?? widget.selectedIndex.toDouble();
    return page.clamp(0.0, (_tabCount - 1).toDouble()).toDouble();
  }

  Widget _buildTab(
    int index,
    String label,
    String? count,
    TextStyle labelBase,
    TextStyle countStyle,
  ) {
    final selected = index == _clampIndex(widget.selectedIndex);
    final labelStyle = labelBase.copyWith(
      color: selected ? AppColors.white : AppColors.secondaryText,
      fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
    );
    final semanticLabel = count == null ? label : '$label，$count';
    return SizedBox(
      width: _tabWidth,
      height: _barHeight,
      child: Semantics(
        key: ValueKey('video-detail-tab-$index'),
        label: semanticLabel,
        selected: selected,
        button: true,
        excludeSemantics: true,
        onTap: () => _handleTabTap(index),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: () => _handleTabTap(index),
            borderRadius: BorderRadius.circular(6),
            mouseCursor: SystemMouseCursors.click,
            overlayColor: _overlayColor,
            child: Center(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: label, style: labelStyle),
                    if (count != null)
                      TextSpan(text: ' $count', style: countStyle),
                  ],
                ),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTabBar(ThemeData theme) {
    final labelBase = (theme.textTheme.titleMedium ?? const TextStyle())
        .copyWith(fontSize: AppTheme.sectionTitleSize, height: 1.2);
    final countStyle = (theme.textTheme.bodySmall ?? const TextStyle())
        .copyWith(
          fontSize: AppTheme.captionSize,
          fontWeight: FontWeight.w400,
          color: AppColors.secondaryText,
          height: 1.2,
          fontFeatures: const [FontFeature.tabularFigures()],
        );
    final counts = [
      null,
      _countLabel(widget.commentCount),
      _countLabel(widget.danmakuCount),
    ];
    return SizedBox(
      key: const ValueKey('video-detail-tabs'),
      height: _barHeight,
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: _horizontalPadding,
              ),
              child: Row(
                children: [
                  for (var i = 0; i < _tabCount; i++)
                    _buildTab(i, _labels[i], counts[i], labelBase, countStyle),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 1,
            child: ColoredBox(color: AppColors.white.withValues(alpha: 0.08)),
          ),
          ListenableBuilder(
            listenable: _pageController,
            builder: (context, _) {
              final page = _currentPage();
              return Positioned(
                key: const ValueKey('video-detail-tab-indicator'),
                left:
                    _horizontalPadding +
                    (page + 0.5) * _tabWidth -
                    _indicatorWidth / 2,
                bottom: 0,
                child: Container(
                  width: _indicatorWidth,
                  height: _indicatorHeight,
                  decoration: BoxDecoration(
                    color: AppColors.navigationSelected,
                    borderRadius: BorderRadius.circular(_indicatorHeight / 2),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTabBar(theme),
        Expanded(
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context)
                .copyWith(dragDevices: _dragDevices),
            child: NotificationListener<ScrollStartNotification>(
              onNotification: _handleScrollStart,
              child: PageView(
                controller: _pageController,
                pageSnapping: false,
                physics: SwipePagePhysics(
                  startIndex: () => _dragStartIndex,
                  pageCount: _tabCount,
                ),
                onPageChanged: _handlePageChanged,
                children: [
                  _KeepAlivePage(child: widget.overview),
                  _KeepAlivePage(child: widget.comments),
                  _KeepAlivePage(child: widget.danmaku),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _KeepAlivePage extends StatefulWidget {
  const _KeepAlivePage({required this.child});

  final Widget child;

  @override
  State<_KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends State<_KeepAlivePage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}
