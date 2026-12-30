import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_theme.dart';

// 播放器倍速菜单：仅提供倍速单选列表 VideoPlayerSpeedMenu 及其选项行辅助组件，以及按设置按钮位置锚定在其上方右对齐弹出的 rootOverlay 顶层浮层 showVideoPlayerSettingsMenu，点击外部或按 Esc 关闭，不受播放器控制栏自动隐藏、矮容器裁切或全屏 Overlay 遮挡影响。
String formatSpeedLabel(int speedQuarterSteps) =>
    '${speedQuarterSteps ~/ 4}.${const ['0', '25', '5', '75'][(speedQuarterSteps % 4).abs()]}×';

BoxDecoration playerMenuDecoration({double radius = 16}) => BoxDecoration(
  color: AppColors.playerMenuSurface,
  borderRadius: BorderRadius.circular(radius),
);
Widget _radioDot(bool selected) => SizedBox.square(
  dimension: 16,
  child: DecoratedBox(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: selected ? Colors.transparent : AppColors.playerOverlay,
      border: Border.all(
        width: selected ? 1.8 : 1.2,
        color: selected
            ? AppColors.playerSliderActive
            : AppColors.playerSliderInactive,
      ),
    ),
    child: Center(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        width: selected ? 7 : 0,
        height: selected ? 7 : 0,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.white,
        ),
      ),
    ),
  ),
);

Widget _tapRow(
  VoidCallback? onTap,
  double minHeight,
  EdgeInsetsGeometry padding,
  Widget child,
) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 4),
  child: Material(
    color: Colors.transparent,
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: minHeight),
        child: Padding(padding: padding, child: child),
      ),
    ),
  ),
);
Widget _optionRow(
  String label,
  bool selected,
  bool enabled,
  VoidCallback onTap,
) => _tapRow(
  enabled ? onTap : null,
  36,
  const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
  Row(
    children: [
      _radioDot(selected),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          label,
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: AppTheme.captionSize + 1,
            color: !enabled
                ? AppColors.playerDisabled
                : selected
                ? AppColors.white
                : AppColors.playerSecondaryText,
            fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
    ],
  ),
);

class VideoPlayerSpeedMenu extends StatelessWidget {
  const VideoPlayerSpeedMenu({
    super.key,
    required this.speedQuarterSteps,
    required this.changingSpeed,
    required this.onSelectSpeed,
    required this.speedChoices,
    this.maxHeight = 260,
  });

  final int speedQuarterSteps;
  final bool changingSpeed;
  final ValueChanged<int> onSelectSpeed;
  final List<int> speedChoices;
  final double maxHeight;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: playerMenuDecoration(radius: 14),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: 120,
        maxWidth: 168,
        maxHeight: maxHeight,
      ),
      child: IntrinsicWidth(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final steps in speedChoices)
                _optionRow(
                  formatSpeedLabel(steps),
                  steps == speedQuarterSteps,
                  !changingSpeed,
                  () => onSelectSpeed(steps),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<void> showVideoPlayerSettingsMenu({
  required BuildContext anchorContext,
  required Widget Function(BuildContext context, VoidCallback dismiss) builder,
}) {
  final overlay = Overlay.of(anchorContext, rootOverlay: true);
  final anchorBox = anchorContext.findRenderObject() as RenderBox?;
  final overlayBox = overlay.context.findRenderObject() as RenderBox?;
  final anchorRect =
      anchorBox != null &&
          anchorBox.hasSize &&
          overlayBox != null &&
          overlayBox.hasSize
      ? anchorBox.localToGlobal(Offset.zero, ancestor: overlayBox) &
            anchorBox.size
      : null;
  final completer = Completer<void>();
  late final OverlayEntry entry;
  var closed = false;
  void dismiss() {
    if (closed) return;
    closed = true;
    if (entry.mounted) entry.remove();
    entry.dispose();
    if (!completer.isCompleted) completer.complete();
  }

  entry = OverlayEntry(
    builder: (context) => _SettingsOverlay(
      anchorRect: anchorRect,
      builder: builder,
      dismiss: dismiss,
    ),
  );
  overlay.insert(entry);
  return completer.future;
}

class _SettingsOverlay extends StatelessWidget {
  const _SettingsOverlay({
    required this.anchorRect,
    required this.builder,
    required this.dismiss,
  });
  final Rect? anchorRect;
  final Widget Function(BuildContext context, VoidCallback dismiss) builder;
  final VoidCallback dismiss;

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): dismiss,
      },
      child: FocusScope(
        autofocus: true,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0, end: 1),
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          builder: (context, opacity, child) =>
              Opacity(opacity: opacity, child: child),
          child: Stack(
            children: [
              Positioned.fill(
                child: Semantics(
                  label: '关闭设置菜单',
                  button: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: dismiss,
                  ),
                ),
              ),
              Positioned.fill(
                child: Material(
                  type: MaterialType.transparency,
                  child: CustomSingleChildLayout(
                    delegate: _SettingsMenuLayoutDelegate(
                      anchorRect,
                      MediaQuery.paddingOf(context),
                    ),
                    child: Builder(
                      builder: (menuContext) => builder(menuContext, dismiss),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsMenuLayoutDelegate extends SingleChildLayoutDelegate {
  const _SettingsMenuLayoutDelegate(this.anchorRect, this.safePadding);
  final Rect? anchorRect;
  final EdgeInsets safePadding;
  static const double _gap = 8, _edgeMargin = 8;
  EdgeInsets get _insets => safePadding + const EdgeInsets.all(_edgeMargin);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => BoxConstraints(
    maxWidth: math.max(0.0, c.maxWidth - _insets.horizontal),
    maxHeight: math.max(0.0, c.maxHeight - _insets.vertical),
  );
  @override
  Offset getPositionForChild(Size size, Size child) {
    final i = _insets, a = anchorRect;
    final maxLeft = math.max(i.left, size.width - i.right - child.width);
    final maxTop = math.max(i.top, size.height - i.bottom - child.height);
    if (a == null) return Offset(maxLeft, maxTop);
    return Offset(
      math.min(math.max(a.right - child.width, i.left), maxLeft),
      math.min(math.max(a.top - _gap - child.height, i.top), maxTop),
    );
  }

  @override
  bool shouldRelayout(covariant _SettingsMenuLayoutDelegate old) =>
      anchorRect != old.anchorRect || safePadding != old.safePadding;
}
