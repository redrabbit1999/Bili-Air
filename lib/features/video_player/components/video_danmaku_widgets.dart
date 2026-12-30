part of 'video_danmaku_tab.dart';

// 弹幕行与回到当前进度按钮：渲染时间分组头与弹幕文本行、动画显示回到当前进度浮动按钮，并提供弹幕时间格式化。

class _DanmakuRowView extends StatelessWidget {
  const _DanmakuRowView({required this.row});

  final _DanmakuRow row;

  @override
  Widget build(BuildContext context) {
    if (row.kind == _DanmakuRowKind.header) {
      return Align(
        alignment: Alignment.bottomLeft,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text(
            _formatDanmakuTime(row.start),
            style: TextStyle(
              fontSize: AppTheme.captionSize,
              height: 1.2,
              fontWeight: FontWeight.w400,
              color: AppColors.secondaryText.withValues(alpha: 0.55),
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      );
    }
    return SizedBox(
      height: row.height,
      child: Row(
        children: [
          for (var i = 0; i < row.items.length; i++) ...[
            if (i > 0) const SizedBox(width: _itemSpacing),
            Flexible(
              fit: FlexFit.loose,
              child: Text(
                row.items[i].text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                softWrap: false,
                style: TextStyle(
                  fontSize: AppTheme.bodySize,
                  height: 1.25,
                  color: AppColors.white.withValues(alpha: 0.78),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FollowCurrentButton extends StatelessWidget {
  const _FollowCurrentButton({required this.visible, required this.onTap});

  final bool visible;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : const Offset(0, 0.25),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: const Duration(milliseconds: 180),
          child: Material(
            color: AppColors.playerMenuSurface,
            elevation: 2,
            shadowColor: AppColors.black.withValues(alpha: 0.4),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: const BorderSide(color: AppColors.playerBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.my_location, size: 15, color: AppColors.white),
                    SizedBox(width: 6),
                    Text(
                      '回到当前进度',
                      style: TextStyle(
                        fontSize: AppTheme.bodySize,
                        height: 1.2,
                        fontWeight: FontWeight.w500,
                        color: AppColors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

String _formatDanmakuTime(Duration duration) {
  final totalSeconds = duration.inSeconds < 0 ? 0 : duration.inSeconds;
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  String twoDigits(int value) => value.toString().padLeft(2, '0');
  if (hours > 0) {
    return '${twoDigits(hours)}:${twoDigits(minutes)}:${twoDigits(seconds)}';
  }
  return '${twoDigits(minutes)}:${twoDigits(seconds)}';
}
