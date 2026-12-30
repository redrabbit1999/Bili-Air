import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../theme/app_colors.dart';

// 分页列表共用的滚动触底预取、失败后单次滚动重试、视口自动补页、底部与空态组件，以及主页面设置入口。

class PagedScrollTrigger {
  PagedScrollTrigger({this.threshold = 600});
  final double threshold;
  bool _retriedDuringScroll = false;
  void reset() => _retriedDuringScroll = false;

  bool handleScroll(
    ScrollNotification n, {
    required bool hasMore,
    required bool loading,
    required bool hasError,
    required VoidCallback onLoadMore,
  }) {
    if (n.depth != 0) return false;
    if (n is ScrollStartNotification) _retriedDuringScroll = false;
    final double? delta = n is ScrollUpdateNotification
        ? n.scrollDelta
        : n is OverscrollNotification
        ? n.overscroll
        : null;
    if (delta == null ||
        delta <= 0 ||
        n.metrics.extentAfter >= threshold ||
        !hasMore ||
        loading) {
      return false;
    }
    // 失败后每次滚动手势最多重试一次，避免持续失败时无限请求。
    if (hasError) {
      if (_retriedDuringScroll) return false;
      _retriedDuringScroll = true;
    }
    onLoadMore();
    return false;
  }

  void scheduleAutoFill({
    required ScrollController controller,
    required bool Function() mounted,
    required bool Function() canLoadMore,
    required VoidCallback onLoadMore,
  }) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted() || !canLoadMore() || !controller.hasClients) return;
    final p = controller.position;
    if (p.hasContentDimensions && p.extentAfter < threshold) onLoadMore();
  });
}

const ScrollBehavior mouseDragScrollBehavior = _MouseDragScrollBehavior();

class _MouseDragScrollBehavior extends MaterialScrollBehavior {
  const _MouseDragScrollBehavior();
  @override
  Set<PointerDeviceKind> get dragDevices => const {
    PointerDeviceKind.touch,
    PointerDeviceKind.mouse,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
  };
}

class PagedListFooter extends StatelessWidget {
  const PagedListFooter({
    super.key,
    required this.loading,
    this.error,
    required this.errorMessage,
    required this.onRetry,
  });
  final bool loading;
  final Object? error;
  final String errorMessage;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final bottom = 16 + MediaQuery.paddingOf(context).bottom;
    if (loading) {
      return Padding(
        padding: EdgeInsets.only(top: 4, bottom: bottom),
        child: const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      );
    }
    if (error == null) return SizedBox(height: bottom);
    final theme = Theme.of(context),
        muted = theme.colorScheme.onSurface.withValues(alpha: 0.7);
    return Padding(
      padding: EdgeInsets.only(top: 8, bottom: bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            errorMessage,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          TextButton(onPressed: onRetry, child: const Text('重试')),
        ],
      ),
    );
  }
}

class PagedEmptyState extends StatelessWidget {
  const PagedEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });
  final IconData icon;
  final String title;
  final String? subtitle, actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context),
        colors = theme.colorScheme,
        muted = colors.onSurface.withValues(alpha: 0.7);
    return Center(
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Icon(icon, size: 36, color: muted),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 8),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: muted),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Widget buildHomeSettingsAction(BuildContext context) => IconButton(
  onPressed: () => context.push('/settings'),
  tooltip: '设置',
  icon: Builder(
    builder: (context) {
      final size = IconTheme.of(context).size ?? 26;
      return SvgPicture.asset(
        'assets/icons/cog-outline.svg',
        width: size,
        height: size,
        colorFilter: const ColorFilter.mode(AppColors.white, BlendMode.srcIn),
      );
    },
  ),
);
