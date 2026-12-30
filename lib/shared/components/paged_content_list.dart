import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../errors/app_error.dart';
import 'error_message.dart';
import 'paged_items_controller.dart';
import 'paged_scroll.dart';

// 通用分页内容列表框架：统一监听 PagedItemsController 渲染加载/错误/空态/内容分支，
// 接管滚动触底、视口自动补页与底部重试栏。

typedef PagedContentBuilder<T> = Widget Function(
  BuildContext context,
  PagedItemsController<T> controller,
  ScrollController scrollController,
  Widget footer,
);
typedef PagedEmptyBuilder<T> = Widget Function(
  BuildContext context,
  PagedItemsController<T> controller,
);
typedef PagedFooterBuilder<T> = Widget Function(
  BuildContext context,
  PagedItemsController<T> controller,
);

class PagedContentList<T> extends StatefulWidget {
  const PagedContentList({
    super.key,
    required this.controller,
    required this.contentBuilder,
    required this.onRetry,
    required this.emptyBuilder,
    this.threshold = 600,
    this.autoFill = true,
    this.onLoadMore,
    this.canAutoFill,
    this.scrollHasMore,
    this.scrollLoading,
    this.scrollHasError,
    this.isLoading,
    this.isEmpty,
    this.errorMessage,
    this.header,
    this.footerBuilder,
    this.footerVisible,
    this.footerLoading,
    this.footerErrorMessage,
    this.scrollController,
    this.scrollBehavior,
    this.onRefresh,
  });

  final PagedItemsController<T> controller;
  final PagedContentBuilder<T> contentBuilder;
  final PagedEmptyBuilder<T> emptyBuilder;
  final PagedFooterBuilder<T>? footerBuilder;
  final ScrollController? scrollController;
  final ScrollBehavior? scrollBehavior;
  final RefreshCallback? onRefresh;
  final VoidCallback onRetry;
  final Widget? header;
  final double threshold;
  final bool autoFill;
  final Future<void> Function()? onLoadMore;
  final String Function(Object error)? errorMessage, footerErrorMessage;
  final bool Function(PagedItemsController<T> c)? canAutoFill,
      scrollHasMore,
      scrollLoading,
      scrollHasError;
  final bool Function(PagedItemsController<T> c)? isLoading,
      isEmpty,
      footerVisible,
      footerLoading;

  @override
  State<PagedContentList<T>> createState() => PagedContentListState<T>();
}

class PagedContentListState<T> extends State<PagedContentList<T>> {
  ScrollController? _internalScrollController;
  PagedScrollTrigger? _internalTrigger;

  ScrollController get _scrollController =>
      widget.scrollController ??
      (_internalScrollController ??= ScrollController());
  PagedScrollTrigger get _trigger =>
      _internalTrigger ??= PagedScrollTrigger(threshold: widget.threshold);

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerChanged);
    if (widget.autoFill) scheduleAutoFill(); // 首屏数据可能已就绪，挂载后补一次视口自动补页。
  }

  @override
  void didUpdateWidget(covariant PagedContentList<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
    }
    if (oldWidget.threshold != widget.threshold) _internalTrigger = null;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _internalScrollController?.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  void scheduleAutoFill() {
    if (!widget.autoFill || !mounted) return;
    final c = widget.controller;
    _trigger.scheduleAutoFill(
      controller: _scrollController,
      mounted: () => mounted,
      onLoadMore: _handleLoadMore,
      canLoadMore: () =>
          widget.canAutoFill?.call(c) ??
          (!c.loading &&
              !c.loadingMore &&
              c.hasMore &&
              c.error == null &&
              c.moreError == null),
    );
  }

  void resetScrollTrigger() => _trigger.reset();

  void _handleLoadMore() => unawaited(_loadMore());
  Future<void> _loadMore() async {
    await (widget.onLoadMore?.call() ?? widget.controller.loadMore());
    if (mounted) scheduleAutoFill();
  }

  Widget _errorWidget(Object error) => ErrorMessage(
    message:
        widget.errorMessage?.call(error) ??
        AppError.from(error).message('加载失败'),
    onRetry: widget.onRetry,
  );

  Widget _footerWidget(PagedItemsController<T> c) {
    if (widget.footerVisible?.call(c) == false) return const SizedBox.shrink();
    if (widget.footerBuilder case final build?) return build(context, c);
    final error = c.moreError;
    return PagedListFooter(
      loading: widget.footerLoading?.call(c) ?? c.loadingMore,
      error: error,
      onRetry: _handleLoadMore,
      errorMessage: error == null
          ? '加载更多失败'
          : widget.footerErrorMessage?.call(error) ?? '加载更多失败',
    );
  }

  bool _onScrollMetrics(ScrollMetricsNotification n) {
    if (n.depth == 0) scheduleAutoFill();
    return false;
  }

  bool _onScrollNotification(ScrollNotification n) {
    final c = widget.controller;
    return _trigger.handleScroll(
      n,
      hasMore:
          widget.scrollHasMore?.call(c) ??
          (c.hasMore && !c.loading && c.error == null),
      loading: widget.scrollLoading?.call(c) ?? (c.loading || c.loadingMore),
      hasError: widget.scrollHasError?.call(c) ?? (c.moreError != null),
      onLoadMore: _handleLoadMore,
    );
  }

  Widget _wrapScrollListeners(Widget child) {
    final scroll = NotificationListener<ScrollNotification>(
      onNotification: _onScrollNotification,
      child: child,
    );
    return widget.autoFill
        ? NotificationListener<ScrollMetricsNotification>(
            onNotification: _onScrollMetrics,
            child: scroll,
          )
        : scroll;
  }

  Widget _withFooter(Widget content, Widget footer) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(child: _wrapScrollListeners(content)),
      footer,
    ],
  );

  Widget _buildContentLayout(BuildContext context) {
    final c = widget.controller;
    final Widget body;
    if (widget.isLoading?.call(c) ?? (c.loading && c.items.isEmpty)) {
      body = const Center(child: CircularProgressIndicator());
    } else if (c.error != null) {
      body = _errorWidget(c.error!);
    } else if (widget.isEmpty?.call(c) ?? c.items.isEmpty) {
      body = _withFooter(widget.emptyBuilder(context, c), _footerWidget(c));
    } else {
      final footer = _footerWidget(c);
      body = _withFooter(
        widget.contentBuilder(context, c, _scrollController, footer),
        footer,
      );
    }
    var region = body;
    if (widget.onRefresh case final onRefresh?) {
      region = RefreshIndicator(onRefresh: onRefresh, child: region);
    }
    if (widget.scrollBehavior case final behavior?) {
      region = ScrollConfiguration(behavior: behavior, child: region);
    }
    return region;
  }

  @override
  Widget build(BuildContext context) {
    final body = _buildContentLayout(context), header = widget.header;
    return header == null
        ? body
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              Expanded(child: body),
            ],
          );
  }
}
