import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'background_json.dart';

// 提供基于 SharedPreferences 的 JSON 持久化基类，统一加载、串行写入与状态通知。

abstract class PrefsJsonStore extends ChangeNotifier {
  PrefsJsonStore(
    this.prefsKey, {
    this.preferencesLoader = SharedPreferences.getInstance,
  });
  final String prefsKey;
  final Future<SharedPreferences> Function() preferencesLoader;
  bool _loaded = false, _disposed = false;
  Future<void>? _loadFuture;
  Future<void> _writeChain = Future.value();
  Future<void> ensureLoaded() =>
      _loaded ? Future.value() : _loadFuture ??= _load();
  Future<void> _load() async {
    try {
      final prefs = await preferencesLoader();
      final raw = prefs.getString(prefsKey);
      if (raw == null || raw.isEmpty) {
        restoreFromJson(null); // 无存档时交由子类初始化默认状态。
      } else {
        try {
          restoreFromJson(await decodeJsonInBackground(raw));
        } catch (_) {} // 忽略损坏的本地缓存，保持空状态。
      }
      _loaded = true;
      safeNotify();
    } finally {
      _loadFuture = null;
    }
  }

  void restoreFromJson(Object? decoded);
  Future<T> enqueueWrite<T>(
    Future<T> Function(SharedPreferences prefs) action,
  ) {
    final next = _writeChain
        .catchError((_) {})
        .then((_) async => action(await preferencesLoader()));
    _writeChain = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<void> persistJson(Object? data, {String? errorMessage}) =>
      enqueueWrite((prefs) async {
        final encoded = await encodeJsonInBackground(data);
        if (!await prefs.setString(prefsKey, encoded) && errorMessage != null) {
          throw StateError(errorMessage);
        }
      });
  Future<void> persistJsonWithRollback(
    VoidCallback apply,
    VoidCallback rollback,
    Object? data, {
    String? errorMessage,
  }) async {
    apply();
    try {
      await persistJson(data, errorMessage: errorMessage);
    } catch (_) {
      rollback();
      rethrow;
    }
    safeNotify();
  }

  void safeNotify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
