import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../theme/app_colors.dart';
import '../window_title_bar.dart';

// 主页面共用的顶部导航栏（固定双图标标签）、滑动指示器和通用操作按钮样式。
WidgetStateProperty<Color?> whiteOverlayColor({
  double pressedOpacity = 0.18,
  double hoveredOpacity = 0.10,
}) => WidgetStateProperty.resolveWith<Color?>((states) {
  if (states.contains(WidgetState.pressed)) {
    return Colors.white.withValues(alpha: pressedOpacity);
  }
  if (states.contains(WidgetState.hovered) ||
      states.contains(WidgetState.focused)) {
    return Colors.white.withValues(alpha: hoveredOpacity);
  }
  return Colors.transparent;
});

// 标题栏操作按钮/图标尺寸随标题栏高度变化。
double homeHeaderActionSizeFor(double height) =>
    (height - 12).clamp(28.0, 40.0).toDouble();
double homeHeaderIconSizeFor(double height) =>
    height >= 46 ? 22.0 : (height >= 36 ? 20.0 : 18.0);

// 标题栏右侧操作按钮组：统一圆形点击区、紧凑点击目标、图标尺寸与可选叠色。
Widget buildHomeHeaderActions({
  required List<Widget> actions,
  required double actionSize,
  required double iconSize,
  required Color foregroundColor,
  WidgetStateProperty<Color?>? overlayColor,
}) => IconTheme.merge(
  data: IconThemeData(size: iconSize, color: AppColors.white),
  child: IconButtonTheme(
    data: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: foregroundColor,
        minimumSize: Size.square(actionSize),
        maximumSize: Size.square(actionSize),
        padding: EdgeInsets.zero,
        iconSize: iconSize,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: const CircleBorder(),
      ).copyWith(overlayColor: overlayColor),
    ),
    child: Row(mainAxisSize: MainAxisSize.min, children: actions),
  ),
);

class HomeNavigationBar extends StatefulWidget {
  const HomeNavigationBar({
    super.key,
    required this.selectedIndex,
    this.actions = const [],
    this.pageController,
    this.titleBarMetrics,
    this.showSubscriptionBadge = false,
  });

  final int selectedIndex;
  final List<Widget> actions;
  final PageController? pageController;
  final bool showSubscriptionBadge;
  // 非空时以标题栏样式铺在 macOS 标准标题栏内，并为左侧窗口按钮留出位置。
  final WindowTitleBarMetrics? titleBarMetrics;

  @override
  State<HomeNavigationBar> createState() => _HomeNavigationBarState();
}

// 固定双图标导航布局、滑动指示器与响应式操作区。
const _tabs = [
  (label: '订阅', icon: Icons.people_outline, route: '/following'),
  (label: '推荐', icon: Icons.local_fire_department_outlined, route: '/popular'),
];
typedef _Tab = ({String label, IconData icon, String route});

class _HomeNavigationBarState extends State<HomeNavigationBar> {
  static const _tabWidth = 60.0, _tabHeightBase = 48.0, _iconBase = 18.0;
  static const _indicatorWidth = 14.0,
      _indicatorHeight = 2.0,
      _indicatorGap = 4.0;
  static final _actionOverlay = whiteOverlayColor();

  int get _selectedIndex =>
      widget.selectedIndex.clamp(0, _tabs.length - 1).toInt();
  bool get _compact => widget.titleBarMetrics?.enabled ?? false;
  double get _tabHeight =>
      _compact ? widget.titleBarMetrics!.height : _tabHeightBase;
  double get _iconSize => _compact
      ? homeHeaderIconSizeFor(widget.titleBarMetrics!.height)
      : _iconBase;
  double get _verticalPadding => _compact
      ? ((widget.titleBarMetrics!.height - 42) / 2).clamp(0.0, 5.0).toDouble()
      : 3.0;
  double get _indicatorTop => (_tabHeight / 2 + _iconSize / 2 + _indicatorGap)
      .clamp(0.0, _tabHeight - _indicatorHeight)
      .toDouble();

  double _pageOf(int selectedIndex) {
    final controller = widget.pageController;
    final page = controller != null && controller.hasClients
        ? controller.page ?? selectedIndex.toDouble()
        : selectedIndex.toDouble();
    return page.clamp(0.0, (_tabs.length - 1).toDouble()).toDouble();
  }

  Widget _buildDestination(_Tab destination, int index, int selectedIndex) {
    final selected = index == selectedIndex, compact = _compact;
    final showBadge = index == 0 && !selected && widget.showSubscriptionBadge;
    final icon = Icon(destination.icon, size: _iconSize);
    final button = TextButton(
      onPressed: () => context.go(destination.route),
      style:
          TextButton.styleFrom(
            shape: const CircleBorder(),
            minimumSize: compact ? Size.zero : null,
            padding: compact ? EdgeInsets.zero : null,
            visualDensity: compact ? VisualDensity.standard : null,
            tapTargetSize: compact ? MaterialTapTargetSize.shrinkWrap : null,
          ).copyWith(
            foregroundColor: WidgetStatePropertyAll<Color>(
              selected ? AppColors.navigationSelected : AppColors.white,
            ),
            overlayColor: whiteOverlayColor(
              pressedOpacity: 0.10,
              hoveredOpacity: 0.06,
            ),
          ),
      child: showBadge
          ? Stack(
              clipBehavior: Clip.none,
              children: [
                icon,
                PositionedDirectional(
                  top: -2,
                  end: -4,
                  child: Container(
                    key: const ValueKey('home-navigation-subscription-badge'),
                    width: _compact ? 6.0 : 7.0,
                    height: _compact ? 6.0 : 7.0,
                    decoration: const BoxDecoration(
                      color: AppColors.navigationSelected,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ],
            )
          : icon,
    );
    final tab = Tooltip(
      message: destination.label,
      excludeFromSemantics: true,
      child: button,
    );
    return SizedBox(
      width: _tabWidth,
      height: _tabHeight,
      child: Semantics(
        label: showBadge ? '${destination.label}，有新更新' : destination.label,
        selected: selected,
        child: compact
            ? Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: 3,
                  vertical: _verticalPadding,
                ),
                child: tab,
              )
            : tab,
      ),
    );
  }

  Widget _buildTabs() => SizedBox(
    key: const ValueKey('home-navigation-tabs'),
    width: _tabWidth * _tabs.length,
    child: ListenableBuilder(
      listenable: widget.pageController ?? const AlwaysStoppedAnimation(0),
      builder: (context, _) {
        final selected = _selectedIndex, page = _pageOf(selected);
        return Stack(
          children: [
            PositionedDirectional(
              key: const ValueKey('home-navigation-indicator'),
              top: _indicatorTop,
              start: (page + 0.5) * _tabWidth - _indicatorWidth / 2,
              child: Container(
                width: _indicatorWidth,
                height: _indicatorHeight,
                decoration: BoxDecoration(
                  color: AppColors.navigationSelected,
                  borderRadius: BorderRadius.circular(_indicatorHeight / 2),
                ),
              ),
            ),
            Row(
              children: [
                for (var i = 0; i < _tabs.length; i++)
                  _buildDestination(_tabs[i], i, selected),
              ],
            ),
          ],
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme, compact = _compact;
    final actionSize = compact
        ? homeHeaderActionSizeFor(widget.titleBarMetrics!.height)
        : 48.0;
    final actionCount = widget.actions.isEmpty ? 1 : widget.actions.length;
    final actionRow = compact
        ? buildHomeHeaderActions(
            actions: widget.actions,
            actionSize: actionSize,
            iconSize: _iconSize,
            foregroundColor: colorScheme.onSurface,
            overlayColor: _actionOverlay,
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: widget.actions,
          );
    final content = Row(
      children: [
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: _buildTabs()),
        ),
        // 所有主页预留相同的操作区，避免按钮数量变化时导航位置跳动。
        SizedBox(
          width: compact
              ? actionSize * actionCount + 8
              : (actionSize * actionCount > 96 ? actionSize * actionCount : 96),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              IconTheme.merge(
                data: IconThemeData(size: _iconSize, color: AppColors.white),
                child: actionRow,
              ),
            ],
          ),
        ),
      ],
    );
    if (!compact) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 16, 4),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: kMinInteractiveDimension,
          ),
          child: content,
        ),
      );
    }
    final height = widget.titleBarMetrics!.height;
    return SizedBox(
      height: height,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          widget.titleBarMetrics!.leadingInset,
          0,
          height >= 44 ? 16 : 12,
          0,
        ),
        child: content,
      ),
    );
  }
}
