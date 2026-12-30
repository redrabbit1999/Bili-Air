import 'package:material_ui/material_ui.dart';

import '../../theme/app_colors.dart';
import '../../theme/app_theme.dart';
import '../window_title_bar.dart';
import 'home_navigation_bar.dart';

// 普通二级页面的自适应页面骨架：macOS 窗口模式把返回键、标题与右侧操作按钮放进原生标题栏，其余平台保留原有 AppBar。

class PageTitleScaffold extends StatelessWidget {
  const PageTitleScaffold({
    super.key,
    required this.title,
    required this.body,
    this.centerTitle,
    this.actions = const [],
  });

  final String title;
  final Widget body;
  // 透传给 AppBar 的居中设置；为空时保持各平台默认，标题栏模式下默认居中。
  final bool? centerTitle;
  // 标题栏右侧操作按钮：非标题栏模式放入 AppBar，macOS 窗口模式放入标题栏右侧。
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: WindowTitleBar.instance,
    builder: (context, _) {
      final metrics = WindowTitleBar.instance.metrics;
      if (!metrics.enabled) {
        return Scaffold(
          appBar: AppBar(
            title: Text(
              title,
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontSize: AppTheme.pageTitleSize),
            ),
            centerTitle: centerTitle,
            actions: actions.isEmpty ? null : actions,
          ),
          body: body,
        );
      }
      return Scaffold(
        body: Column(
          children: [
            SizedBox(
              height: metrics.height,
              child: _buildWindowHeader(context, metrics),
            ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: body,
              ),
            ),
          ],
        ),
      );
    },
  );

  // 窗口标题栏中的返回键、标题与右侧操作按钮：避开红绿灯按钮，保留整条标题栏的拖动与悬浮体验。
  Widget _buildWindowHeader(
    BuildContext context,
    WindowTitleBarMetrics metrics,
  ) {
    final theme = Theme.of(context), canPop = Navigator.of(context).canPop();
    final buttonSize = homeHeaderActionSizeFor(metrics.height);
    final iconSize = metrics.height >= 46 ? 22.0 : 18.0;
    final overlayColor = whiteOverlayColor();
    final backButton = canPop
        ? IconButton(
            key: const ValueKey('page-title-bar-back'),
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back),
            iconSize: iconSize,
            padding: EdgeInsets.zero,
            constraints: BoxConstraints.tightFor(
              width: buttonSize,
              height: buttonSize,
            ),
            style: IconButton.styleFrom(
              foregroundColor: AppColors.white,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: const CircleBorder(),
            ).copyWith(overlayColor: overlayColor),
          )
        : null;
    final actionsRow = actions.isEmpty
        ? null
        : buildHomeHeaderActions(
            actions: actions,
            actionSize: buttonSize,
            iconSize: iconSize,
            foregroundColor: AppColors.white,
            overlayColor: overlayColor,
          );
    final centered = centerTitle ?? true;
    final titleText = MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Text(
        title,
        key: const ValueKey('page-title-bar-title'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: centered ? TextAlign.center : TextAlign.start,
        style: theme.textTheme.titleMedium?.copyWith(
          color: AppColors.white,
          fontSize: AppTheme.sectionTitleSize,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
    if (centered) {
      final baseInset = metrics.leadingInset + (canPop ? buttonSize + 8 : 0.0);
      final leftInset = baseInset > 16 ? baseInset : 16.0;
      final actionsSlot = actionsRow == null
          ? 0.0
          : actions.length * buttonSize + 16 + 8;
      final sideInset = actionsSlot > leftInset ? actionsSlot : leftInset;
      Widget slot({double? left, double? right, required Widget child}) =>
          Positioned(
            left: left,
            right: right,
            top: 0,
            bottom: 0,
            child: Center(child: child),
          );
      return Stack(
        children: [
          if (backButton != null)
            slot(left: metrics.leadingInset, child: backButton),
          slot(left: sideInset, right: sideInset, child: titleText),
          if (actionsRow != null) slot(right: 16, child: actionsRow),
        ],
      );
    }
    return Padding(
      padding: EdgeInsets.only(left: metrics.leadingInset, right: 16),
      child: Row(
        children: [
          if (backButton != null) ...[backButton, const SizedBox(width: 4)],
          Expanded(
            child: Align(alignment: Alignment.centerLeft, child: titleText),
          ),
          if (actionsRow != null) ...[const SizedBox(width: 4), actionsRow],
        ],
      ),
    );
  }
}
