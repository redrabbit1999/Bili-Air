import '../../../shared/prefs_store.dart';

// 管理本地搜索历史关键词的持久化与状态通知。

final bilibiliSearchHistory = SearchHistory();

class SearchHistory extends PrefsJsonStore {
  SearchHistory({
    super.preferencesLoader,
    String storageKey = 'bilibili_search_history',
    this.maxEntries = 20,
  }) : super(storageKey);

  final int maxEntries;
  final List<String> _keywords = [];

  List<String> get keywords => List.unmodifiable(_keywords);

  Future<void> load() => ensureLoaded();

  @override
  void restoreFromJson(Object? decoded) {
    final keywords = <String>[];
    for (final item in decoded is List ? decoded : const []) {
      if (keywords.length >= maxEntries) {
        break;
      }
      if (item is! String) {
        continue;
      }
      final keyword = item.trim(), lower = keyword.toLowerCase();
      if (keyword.isEmpty || keywords.any((e) => e.toLowerCase() == lower)) {
        continue;
      }
      keywords.add(keyword);
    }
    _keywords
      ..clear()
      ..addAll(keywords);
  }

  Future<void> record(String keyword) {
    final normalized = keyword.trim();
    if (normalized.isEmpty) {
      return Future.value();
    }
    return _mutate((current) {
      final updated = List<String>.of(current)
        ..removeWhere((e) => e.toLowerCase() == normalized.toLowerCase());
      updated.insert(0, normalized);
      if (updated.length > maxEntries) {
        updated.removeRange(maxEntries, updated.length);
      }
      return updated;
    }, '保存搜索历史失败');
  }

  Future<void> remove(String keyword) {
    final lower = keyword.trim().toLowerCase();
    if (lower.isEmpty) {
      return Future.value();
    }
    return _mutate(
      (current) =>
          List<String>.of(current)
            ..removeWhere((e) => e.toLowerCase() == lower),
      '删除搜索历史失败',
    );
  }

  Future<void> clear() => _mutate((_) => const <String>[], '清除搜索历史失败');

  Future<void> _mutate(
    List<String> Function(List<String> current) update,
    String errorMessage,
  ) async {
    await load();
    final previous = List<String>.of(_keywords), updated = update(previous);
    await persistJsonWithRollback(
      () => _keywords
        ..clear()
        ..addAll(updated),
      () => _keywords
        ..clear()
        ..addAll(previous),
      updated,
      errorMessage: errorMessage,
    );
  }
}
