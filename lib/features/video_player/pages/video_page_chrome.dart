part of 'video_page.dart';

// 视频页界面外壳：承载响应式布局分支、标题栏控件、圆角描边面板与加载/错误占位视图。

extension _VideoPageChrome on _VideoPageState {
  bool _shouldUseSplitLayout(Size size) =>
      size.width >= _VideoPageState._splitMinWidth &&
      size.height >= _VideoPageState._splitMinHeight;

  BoxDecoration _outlinedDecoration(double radius) => BoxDecoration(
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: AppColors.white.withValues(alpha: 0.08)),
  );

  Widget _titleBarOverlay(String? title) {
    final bar = WindowTitleBar.instance.metrics;
    if (!bar.enabled) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      right: 0,
      top: 0,
      height: bar.height,
      child: RepaintBoundary(child: _titleBar(bar, title)),
    );
  }

  Widget _pageFrame(Widget content, String title) => ColoredBox(
    color: AppColors.black,
    child: Stack(
      fit: StackFit.expand,
      children: [content, _titleBarOverlay(title)],
    ),
  );

  // 窄屏：固定 16:9 播放器在上，无边框背景的信息面板延伸至屏幕底边。
  Widget _stackedContent(Widget player, Widget panelContent) {
    final p = MediaQuery.paddingOf(context);
    return SafeArea(
      top: true,
      bottom: false,
      left: false,
      right: false,
      child: Column(
        children: [
          RepaintBoundary(child: player),
          Expanded(
            child: Padding(
              padding: EdgeInsets.fromLTRB(p.left, 6, p.right, 0),
              child: RepaintBoundary(
                child: _panel(panelContent, framed: false),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 宽屏：左栏等高播放器，右栏圆角描边深灰信息面板；栏间距与边距 16px，右栏宽 280–520px。
  Widget _splitContent(Widget player, Widget panelContent) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    return SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.only(top: 16, bottom: 16 + bottom),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: _VideoPageState._splitMaxContentWidth,
            ),
            child: LayoutBuilder(
              builder: (context, c) {
                const horizontal = 16.0, gap = 16.0;
                final row = math.max(0.0, c.maxWidth - horizontal * 2 - gap);
                final right = (row * 0.34).clamp(280.0, 520.0).toDouble();
                final left = math.max(0.0, row - right);
                final frame = ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: _outlinedDecoration(12),
                    child: player,
                  ),
                );
                return SizedBox(
                  height: c.maxHeight,
                  child: MediaQuery.removePadding(
                    context: context,
                    removeBottom: true,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: horizontal),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(
                            width: left,
                            child: RepaintBoundary(child: frame),
                          ),
                          SizedBox(width: gap),
                          SizedBox(
                            width: right,
                            child: RepaintBoundary(
                              child: _panel(panelContent, framed: true),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  // 信息面板：统一下拉手势；宽屏加圆角描边深灰容器，窄屏仅保留上下 1px 内缩与滚动裁剪。
  Widget _panel(Widget panelContent, {required bool framed}) {
    const radius = 16.0, borderWidth = 1.0, key = ValueKey('video-split-panel');
    final inner = ClipRRect(
      borderRadius: BorderRadius.circular(radius - borderWidth),
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context)
            .copyWith(dragDevices: _VideoPageState._dragDevices),
        child: panelContent,
      ),
    );
    if (!framed) {
      return Padding(
        key: key,
        padding: const EdgeInsets.symmetric(vertical: borderWidth),
        child: inner,
      );
    }
    return DecoratedBox(
      key: key,
      position: DecorationPosition.foreground,
      decoration: _outlinedDecoration(radius),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: ColoredBox(
          color: AppColors.darkGrey,
          child: Padding(
            padding: const EdgeInsets.all(borderWidth),
            child: inner,
          ),
        ),
      ),
    );
  }

  Widget _placeholder(Widget child) => Stack(
    fit: StackFit.expand,
    children: [
      Positioned.fill(child: child),
      if (WindowTitleBar.instance.metrics.enabled)
        _titleBarOverlay(null)
      else
        Positioned(
          top: 4,
          left: 4,
          child: SafeArea(
            child: IconButton(
              tooltip: '返回',
              onPressed: _close,
              icon: const Icon(Icons.arrow_back),
            ),
          ),
        ),
    ],
  );

  // macOS 标题栏控件：红绿灯后依次为返回、标题和右侧的小窗入口。
  Widget _titleBar(WindowTitleBarMetrics bar, String? title) {
    final theme = Theme.of(context);
    final size = homeHeaderActionSizeFor(bar.height);
    final iconSize = bar.height >= 46 ? 22.0 : 18.0;
    Widget button(String tip, IconData icon, VoidCallback? onTap) =>
        _barButton(tip, icon, onTap, size, iconSize);
    return Padding(
      key: const ValueKey('video-title-bar'),
      padding: EdgeInsets.only(left: bar.leadingInset, right: 12),
      child: Row(
        children: [
          button('返回', Icons.arrow_back, _close),
          const SizedBox(width: 4),
          Expanded(
            child: title == null || title.isEmpty
                ? const SizedBox.shrink()
                : Text(
                    title,
                    key: const ValueKey('video-title-bar-title'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: AppColors.white,
                      fontSize: AppTheme.sectionTitleSize,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
          ),
          const SizedBox(width: 8),
          ValueListenableBuilder<bool>(
            valueListenable: _miniPlayerReady,
            builder: (context, ready, _) => button(
              '应用内小窗播放',
              Icons.flip_to_front,
              ready ? _enterMiniPlayer : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _barButton(
    String tip,
    IconData icon,
    VoidCallback? onTap,
    double size,
    double iconSize,
  ) => IconButton(
    tooltip: tip,
    onPressed: onTap,
    icon: Icon(icon),
    iconSize: iconSize,
    padding: EdgeInsets.zero,
    constraints: BoxConstraints.tightFor(width: size, height: size),
    style: IconButton.styleFrom(
      foregroundColor: AppColors.white,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      disabledForegroundColor: AppColors.white.withValues(alpha: 0.3),
      shape: const CircleBorder(),
    ).copyWith(overlayColor: whiteOverlayColor()),
  );
}
