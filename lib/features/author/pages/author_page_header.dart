part of 'author_page.dart';

// 作者页头部区块：作者资料 Hero、投稿工具栏（全部播放与排序切换）及其控件样式。

// 工具栏控件固定高度，保证全部播放按钮与排序切换在不同平台上对齐。
const _authorControlHeight = 26.0;

extension _AuthorPageHeader on _AuthorPageState {
  // 工具栏监听分页状态，使“全部播放”的可用性随已加载投稿更新。
  Widget _buildHeader(Author author) => ListenableBuilder(
    listenable: _videos,
    builder: (context, _) {
      final playable =
          _videoStarted && !_videos.loading && _videos.error == null
          ? _videos.items
          : null;
      // 全部播放在左、排序在右；窄窗口或大字体下自动换行，底部使用共享区块间距。
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, videoGridSectionSpacing),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            _buildPlayAll(
              playable == null || playable.isEmpty
                  ? null
                  : () => _playAll(author, playable),
            ),
            _buildSortToggle(),
          ],
        ),
      );
    },
  );

  // 大字体下等比缩小控件内文字，避免窄屏挤压布局。
  Widget _clampedLabel(Widget child) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.2,
    child: FittedBox(fit: BoxFit.scaleDown, child: child),
  );

  // 作者页控件共用的紧凑按钮样式：固定高度、紧缩点击区域，可按需覆盖配色与圆角。
  ButtonStyle _controlStyle({
    required EdgeInsetsGeometry padding,
    Color? backgroundColor,
    Color? foregroundColor,
    Color? overlayColor,
    OutlinedBorder? shape,
    TextStyle? textStyle,
  }) => TextButton.styleFrom(
    minimumSize: const Size(0, _authorControlHeight),
    maximumSize: const Size(double.infinity, _authorControlHeight),
    padding: padding,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    overlayColor: overlayColor,
    shape: shape,
    textStyle: textStyle,
    backgroundColor: backgroundColor,
    disabledBackgroundColor: backgroundColor,
    foregroundColor: foregroundColor,
    disabledForegroundColor: foregroundColor,
  );

  // 全部播放按钮：以当前排序从第一个投稿开始连播，窄屏大字体下等比缩小。
  Widget _buildPlayAll(VoidCallback? onPressed) {
    // 主题文字样式自带白色，必须显式指定前景色，否则浅底上文字会看不清。
    final labelStyle = Theme.of(context).textTheme.bodySmall?.copyWith(
      fontWeight: FontWeight.w500,
      color: AppColors.mutedForeground,
    );
    return TextButton(
      key: const ValueKey('author-play-all'),
      onPressed: onPressed,
      style: _controlStyle(
        padding: const EdgeInsets.only(left: 10, right: 12),
        backgroundColor: AppColors.mutedBackground,
        foregroundColor: AppColors.mutedForeground,
        overlayColor: AppColors.mutedOverlay,
        shape: const StadiumBorder(),
        textStyle: labelStyle,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.play_arrow_rounded,
            size: 16,
            color: AppColors.mutedForeground,
          ),
          const SizedBox(width: 3),
          Flexible(
            child: _clampedLabel(Text('全部播放', maxLines: 1, style: labelStyle)),
          ),
        ],
      ),
    );
  }

  // 纯文字排序切换：仅以文字颜色和字重区分选中态，在最新发布和最多播放之间切换。
  Widget _buildSortToggle() {
    final theme = Theme.of(context);
    return Row(
      key: const ValueKey('author-video-sort'),
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final sort in AuthorVideoSort.values) _buildSortTab(theme, sort),
      ],
    );
  }

  Widget _buildSortTab(ThemeData theme, AuthorVideoSort sort) {
    final selected = sort == _sort,
        foreground = selected
            ? theme.colorScheme.primary
            : AppColors.mutedForeground;
    return Semantics(
      key: ValueKey('author-sort-${sort.name}'),
      button: true,
      selected: selected,
      child: TextButton(
        onPressed: () => _selectSort(sort),
        style: _controlStyle(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          backgroundColor: Colors.transparent,
          foregroundColor: foreground,
          overlayColor: Colors.transparent,
        ),
        child: _clampedLabel(
          Text(
            sort.label,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
              color: foreground,
            ),
          ),
        ),
      ),
    );
  }

  // 作者信息区：头像、昵称、粉丝/投稿标签与订阅按钮同行展示。
  Widget _buildHero(Author author) {
    final theme = Theme.of(context);
    final nameStyle = theme.textTheme.titleLarge?.copyWith(
      color: AppColors.white,
      fontWeight: FontWeight.w500,
      height: 1.2,
    );
    final tagStyle = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.secondaryText,
      height: 1.35,
    );
    Widget tag(String key, String label) => Container(
      key: ValueKey(key),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: const ShapeDecoration(
        color: AppColors.mutedBackground,
        shape: StadiumBorder(),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: tagStyle,
      ),
    );
    final fans = author.fans, videoCount = author.videoCount;
    final tags = <Widget>[
      if (fans != null) tag('author-fans', '粉丝 ${formatCountCn(fans)}'),
      if (videoCount != null)
        tag('author-video-count', '投稿 ${formatCountCn(videoCount)}'),
    ];
    final hero = Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Row(
        children: [
          AuthorAvatar(url: author.avatar, radius: 44),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  author.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: nameStyle,
                ),
                // 标签数量不固定且大字体下可能换行，用 Wrap 避免挤压订阅按钮。
                if (tags.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Wrap(spacing: 8, runSpacing: 6, children: tags),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          SubscriptionButton(author: author),
        ],
      ),
    );
    // 头部可用宽度有限，限制文字放大倍数避免极窄窗口下作者信息溢出。
    return MediaQuery.withClampedTextScaling(maxScaleFactor: 1.4, child: hero);
  }
}
