// 全局内存缓存回收注册表，统一在退后台或系统内存压力时释放各类缓存。
typedef CacheTrimmer = void Function({bool clearAll});

class MemoryCacheRegistry {
  MemoryCacheRegistry._();
  static final List<CacheTrimmer> _trimmers = [];
  static final Set<Object> _tokens = {};

  static void registerOnce(Object token, CacheTrimmer trimmer) {
    if (!_tokens.add(token)) return;
    _trimmers.add(trimmer);
  }

  static void trimAll({bool clearAll = false}) {
    for (final trim in List.of(_trimmers)) {
      trim(clearAll: clearAll);
    }
  }
}
