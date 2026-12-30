import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../services/video_service.dart';
import 'expand_toggle_button.dart';

// 视频选集面板：宽窄屏连续信息面板内统一的内嵌形态，简约无卡片外观、无背景与内边距；标题行左标题、右展开按钮，其下始终展示当前播放摘要（收起时也显示，展开后仍只显示一次），可选 currentLineName 非空时摘要展示为“正在播放 · 线路名 · P分P序号 标题”，为空或空白时保持“正在播放 · P分P序号 标题”；展开后展示数字分 P 网格并自动定位当前分 P；网格最多显示 3 行，超出时仅在网格内部滚动，避免与外部信息面板产生冲突滚动。

class EpisodePanel extends StatefulWidget {
  const EpisodePanel({
    super.key,
    required this.details,
    required this.partIndex,
    required this.expanded,
    required this.onToggleExpanded,
    required this.onSelectPart,
    this.currentLineName,
  });

  final VideoDetails details;
  final int partIndex;
  final bool expanded;
  final VoidCallback onToggleExpanded;
  final ValueChanged<int> onSelectPart;
  final String? currentLineName;

  @override
  State<EpisodePanel> createState() => _EpisodePanelState();
}

class _EpisodePanelState extends State<EpisodePanel> {
  static const double _cellHeight = 46, _spacing = 8, _radius = 10;
  static const int _maxVisibleRows = 3;

  int _columns = 0;
  ScrollController? _scrollController;

  @override
  void initState() {
    super.initState();
    _scheduleScrollToCurrent();
  }

  @override
  void didUpdateWidget(covariant EpisodePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.partIndex != widget.partIndex ||
        oldWidget.expanded != widget.expanded ||
        oldWidget.details != widget.details) {
      _scheduleScrollToCurrent();
    }
  }

  @override
  void dispose() {
    _scrollController?.dispose();
    super.dispose();
  }

  int get _currentIndex =>
      widget.partIndex.clamp(0, widget.details.parts.length - 1);

  void _scheduleScrollToCurrent() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToCurrent());

  // 将当前分 P 所在行滚动到面板视口中央，并限制在有效滚动范围内。
  void _scrollToCurrent() {
    if (!mounted) return;
    final controller = _scrollController, parts = widget.details.parts;
    if (controller == null ||
        !controller.hasClients ||
        _columns <= 0 ||
        parts.isEmpty) {
      return;
    }
    final position = controller.position, row = _currentIndex ~/ _columns;
    final target =
        row * (_cellHeight + _spacing) -
        (position.viewportDimension - _cellHeight) / 2;
    final offset = target.clamp(0.0, position.maxScrollExtent).toDouble();
    if ((controller.offset - offset).abs() > 0.5) controller.jumpTo(offset);
  }

  Widget _buildCell(ThemeData theme, int index, int currentIndex) {
    final selected = index == currentIndex, label = 'P${index + 1}';
    final foreground = selected ? AppColors.black : AppColors.white;
    final radius = BorderRadius.circular(_radius);
    void select() => widget.onSelectPart(index);
    return Semantics(
      key: ValueKey('video-part-$index'),
      container: true,
      button: true,
      selected: selected,
      label: selected ? '$label，正在播放' : label,
      onTap: select,
      child: ExcludeSemantics(
        child: Material(
          color: selected
              ? AppColors.white
              : AppColors.white.withValues(alpha: 0.06),
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            borderRadius: radius,
            onTap: select,
            overlayColor: WidgetStateProperty.resolveWith(
              (states) =>
                  states.contains(WidgetState.pressed) ||
                      states.contains(WidgetState.hovered) ||
                      states.contains(WidgetState.focused)
                  ? foreground.withValues(alpha: selected ? 0.08 : 0.10)
                  : null,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: foreground,
                      fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                    ),
                  ),
                ),
                if (selected)
                  const Positioned(
                    right: 5,
                    bottom: 4,
                    child: IgnorePointer(
                      child: Icon(
                        Icons.play_arrow_rounded,
                        size: 12,
                        color: AppColors.black,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGrid(ThemeData theme, int currentIndex) {
    final parts = widget.details.parts;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth,
            columns = width >= 560
                ? 8
                : width >= 420
                ? 6
                : 5;
        if (_columns != 0 && _columns != columns) {
          _scheduleScrollToCurrent();
        }
        _columns = columns;
        final scrollable = (parts.length / columns).ceil() > _maxVisibleRows;
        final grid = GridView.builder(
          key: const PageStorageKey<String>('episode-panel-embedded-grid'),
          primary: false,
          padding: EdgeInsets.zero,
          itemCount: parts.length,
          controller: scrollable
              ? (_scrollController ??= ScrollController())
              : null,
          shrinkWrap: !scrollable,
          physics: !scrollable ? const NeverScrollableScrollPhysics() : null,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: _spacing,
            mainAxisSpacing: _spacing,
            mainAxisExtent: _cellHeight,
          ),
          itemBuilder: (_, index) => _buildCell(theme, index, currentIndex),
        );
        return scrollable
            ? SizedBox(
                height: _maxVisibleRows * (_cellHeight + _spacing) - _spacing,
                child: grid,
              )
            : grid;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), parts = widget.details.parts;
    if (parts.isEmpty) return const SizedBox.shrink();
    final currentIndex = _currentIndex, expanded = widget.expanded;
    final part = parts[currentIndex], line = widget.currentLineName?.trim();
    final prefix = line != null && line.isNotEmpty ? '$line · ' : '';
    final summary = '正在播放 · ${prefix}P${currentIndex + 1} ${part.title}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: Text(
                '选集 · 共 ${parts.length} P',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            ExpandToggleButton(
              key: const ValueKey('episode-panel-toggle'),
              expanded: expanded,
              label: expanded ? '收起' : '展开',
              semanticLabel: expanded ? '收起选集' : '展开选集',
              onTap: widget.onToggleExpanded,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          summary,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall,
        ),
        if (expanded) ...[
          const SizedBox(height: 12),
          _buildGrid(theme, currentIndex),
        ],
      ],
    );
  }
}
