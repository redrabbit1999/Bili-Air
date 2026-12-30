import 'package:material_ui/material_ui.dart';

import '../../../shared/author.dart';
import '../../../theme/app_colors.dart';
import '../subscriptions.dart';

// 作者页和视频简介共用的订阅按钮，处理加载、切换和失败提示。

class SubscriptionButton extends StatefulWidget {
  const SubscriptionButton({super.key, required this.author, this.store});
  final Author author;
  final Subscriptions? store;
  @override
  State<SubscriptionButton> createState() => _SubscriptionButtonState();
}

class _SubscriptionButtonState extends State<SubscriptionButton> {
  late Subscriptions _store;
  late Future<void> _subscriptions;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(covariant SubscriptionButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store ||
        oldWidget.author.id != widget.author.id) {
      _saving = false;
      _attach();
    }
  }

  void _attach() {
    _store = widget.store ?? subscriptions;
    _loadSubscriptions();
  }

  void _loadSubscriptions() {
    // 作者信息可能先于订阅存储就绪，错误由按钮自身的重试入口处理。
    _subscriptions = _store.load()..ignore();
  }

  Future<void> _toggle() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await _store.toggle(widget.author);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('保存订阅失败，请重试')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  ButtonStyle _style(BuildContext context, {required bool subscribed}) {
    final background = subscribed
        ? AppColors.mutedBackground
        : AppColors.subscribeBackground;
    final foreground = subscribed
        ? AppColors.mutedForeground
        : AppColors.subscribeForeground;
    bool active(Set<WidgetState> s) =>
        s.contains(WidgetState.pressed) ||
        s.contains(WidgetState.hovered) ||
        s.contains(WidgetState.focused);
    return ButtonStyle(
      // 未订阅按下时保留白色主操作的反馈；已订阅与排序未选中项共用悬浮叠加色。
      backgroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled)
            ? background
            : (!subscribed && active(s)
                  ? AppColors.subscribePressed
                  : background),
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.disabled)
            ? foreground.withValues(alpha: subscribed ? 0.4 : 0.38)
            : foreground,
      ),
      side: const WidgetStatePropertyAll(BorderSide.none),
      overlayColor: WidgetStateProperty.resolveWith(
        (s) => subscribed && active(s)
            ? AppColors.mutedOverlay
            : Colors.transparent,
      ),
      minimumSize: const WidgetStatePropertyAll(Size(76, 40)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 16),
      ),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: WidgetStatePropertyAll(
        Theme.of(context).textTheme.labelLarge
            ?.copyWith(fontWeight: FontWeight.w500),
      ),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
    );
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _subscriptions,
    builder: (context, state) {
      if (state.hasError) {
        return TextButton(
          onPressed: () => setState(_loadSubscriptions),
          child: const Text('重试订阅'),
        );
      }
      return ListenableBuilder(
        listenable: _store,
        builder: (context, _) {
          final subscribed = _store.contains(widget.author.id),
              ready = state.connectionState == ConnectionState.done && !_saving;
          return FilledButton(
            onPressed: ready ? _toggle : null,
            style: _style(context, subscribed: subscribed),
            child: Text(subscribed ? '已订阅' : '订阅'),
          );
        },
      );
    },
  );
}
