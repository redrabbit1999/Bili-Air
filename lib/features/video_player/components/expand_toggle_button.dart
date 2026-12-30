import 'package:material_ui/material_ui.dart';

// 简介与选集面板共用的展开/收起按钮：语义标签、提示气泡、透明水波纹点击热区与文字图标布局保持一致，仅透传文案与展开状态。

class ExpandToggleButton extends StatelessWidget {
  const ExpandToggleButton({
    super.key,
    required this.expanded,
    required this.label,
    required this.semanticLabel,
    required this.onTap,
  });

  final bool expanded;
  final String label;
  final String semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: semanticLabel,
      child: Tooltip(
        message: semanticLabel,
        excludeFromSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 2,
                children: [
                  Text(label, style: theme.textTheme.bodySmall),
                  Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                    size: 18,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
