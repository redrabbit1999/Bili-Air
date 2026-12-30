import 'dart:collection';

import 'package:flutter/foundation.dart';

// 通用分页数据控制器：统一管理首屏加载、追加、去重、错误保留、重试与代际竞态。

class PageRequest {
  const PageRequest({required this.start, required this.isActive});
  final int start;
  final bool Function() isActive;
}

class PageResult<T> {
  const PageResult({
    required this.items,
    required this.hasMore,
    this.nextStart,
  });
  final List<T> items;
  final bool hasMore;
  final int? nextStart;
}

typedef PageFetcher<T> = Future<PageResult<T>> Function(PageRequest request);

// 分页列表状态控制器，供不同页面复用同一套加载、竞态与错误处理逻辑。
class PagedItemsController<T> extends ChangeNotifier {
  PagedItemsController({
    required PageFetcher<T> fetchPage,
    Object? Function(T item)? idOf,
    this.onReloadError,
    this.onLoadMoreError,
  }) : _fetchPage = fetchPage, // ignore: prefer_initializing_formals
       _idOf = idOf; // ignore: prefer_initializing_formals

  final PageFetcher<T> _fetchPage;
  final Object? Function(T item)? _idOf;
  // 首屏重载失败时回调（列表被保留时 error 为空）；加载更多失败时回调（列表保留且记录 moreError）。
  final void Function(Object error)? onReloadError, onLoadMoreError;

  final List<T> _items = [];
  final Set<Object> _seenKeys = {};
  int _nextStart = 0, _generation = 0;
  late final UnmodifiableListView<T> _itemsView = UnmodifiableListView(_items);
  bool _loading = false,
      _loadingMore = false,
      _hasMore = false,
      _disposed = false;
  Object? _error, _moreError;

  List<T> get items => _itemsView;
  bool get loading => _loading;
  bool get loadingMore => _loadingMore;
  bool get hasMore => _hasMore;
  Object? get error => _error;
  Object? get moreError => _moreError;

  bool _isActive(int generation) => !_disposed && generation == _generation;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // 清空列表与分页状态并复位加载、错误标记，供重载与重置复用。
  void _resetCollection() {
    _items.clear();
    _seenKeys.clear();
    _nextStart = 0;
    _hasMore = _loading = _loadingMore = false;
    _error = _moreError = null;
  }

  // 清空并重新加载首屏；keepItems 为 true 时保留已有列表且失败不覆盖内容，适合下拉刷新。
  Future<bool> reload({bool keepItems = false}) async {
    if (_disposed) return false;
    final generation = ++_generation;
    if (keepItems) {
      _moreError = null;
    } else {
      _resetCollection();
      _loading = true;
      _notify();
    }
    return _run(generation, 0, more: false, keepItems: keepItems);
  }

  // 追加下一页；加载中、没有更多或已销毁时忽略，失败仅记录 moreError 以便重试。
  Future<bool> loadMore() async {
    if (_disposed || _loading || _loadingMore || !_hasMore) return false;
    final generation = _generation, start = _nextStart;
    _loadingMore = true;
    _moreError = null;
    _notify();
    return _run(generation, start, more: true);
  }

  // 请求单页并统一处理代际失效、成功写入与失败回写，供 reload 与 loadMore 复用。
  Future<bool> _run(
    int generation,
    int start, {
    required bool more,
    bool keepItems = false,
  }) async {
    try {
      final result = await _fetchPage(
        PageRequest(start: start, isActive: () => _isActive(generation)),
      );
      if (!_isActive(generation)) return false;
      if (!more) {
        _items.clear();
        _seenKeys.clear();
      }
      _append(result.items);
      _nextStart = result.nextStart ?? start + result.items.length;
      _hasMore = result.hasMore;
      if (!more) {
        _loading = false;
        _error = null;
      }
      _loadingMore = false;
      _moreError = null;
      _notify();
      return true;
    } catch (error) {
      if (!_isActive(generation)) return false;
      _loadingMore = false;
      if (more) {
        _moreError = error;
      } else {
        _loading = false;
        if (!keepItems || _items.isEmpty) _error = error;
      }
      _notify();
      (more ? onLoadMoreError : onReloadError)?.call(error);
      return false;
    }
  }

  void _append(Iterable<T> incoming) {
    final idOf = _idOf;
    for (final item in incoming) {
      final id = idOf?.call(item);
      if (id == null || _seenKeys.add(id)) _items.add(item);
    }
  }

  // 清空列表并作废在途请求，恢复初始空状态。
  void reset() {
    if (_disposed) return;
    _generation += 1;
    _resetCollection();
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation += 1;
    super.dispose();
  }
}
