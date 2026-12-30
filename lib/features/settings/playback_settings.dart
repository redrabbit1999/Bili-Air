import 'package:shared_preferences/shared_preferences.dart';

// 读取和保存默认播放倍速、默认清晰度及双击跳转时间，并为默认 SharedPreferences 读写提供内存缓存。
class PlaybackSettings {
  PlaybackSettings({this.preferencesLoader = SharedPreferences.getInstance});
  static const defaultSeekSeconds = 10,
      minSeekSeconds = 5,
      maxSeekSeconds = 60,
      defaultQuality = 0;
  static const qualityPresets = <(int height, String label)>[
    (0, '自动（最高可用）'),
    (1080, '1080P'),
    (720, '720P'),
    (480, '480P'),
    (360, '360P'),
  ];
  static const _speedKey = 'default_playback_speed_steps';
  static const _seekKey = 'double_tap_seek_seconds';
  static const _qualityKey = 'default_playback_quality';
  static final Map<String, int> _cache = {};
  final Future<SharedPreferences> Function() preferencesLoader;
  static int? get cachedSpeedSteps => _cache[_speedKey];
  static int? get cachedQuality => _cache[_qualityKey];
  static int? get cachedSeekSeconds => _cache[_seekKey];
  bool get _usesDefaultPreferences =>
      identical(preferencesLoader, SharedPreferences.getInstance);
  static String qualityLabel(int quality) {
    for (final preset in qualityPresets) {
      if (preset.$1 == quality) return preset.$2;
    }
    return quality <= 0 ? '自动（最高可用）' : '${quality}P';
  }

  static bool _validQuality(int q) =>
      q == 0 || qualityPresets.any((preset) => preset.$1 == q);
  static bool _validSpeedSteps(int steps) => steps >= 2 && steps <= 16;
  static bool _validSeekSeconds(int s) =>
      s >= minSeekSeconds && s <= maxSeekSeconds && s % 5 == 0;
  Future<int> _loadInt(
    String key,
    int defaultValue,
    bool Function(int) isValid,
  ) async {
    final useCache = _usesDefaultPreferences;
    final cached = useCache ? _cache[key] : null;
    if (cached != null) return cached;
    final stored = (await preferencesLoader()).getInt(key);
    final resolved = stored != null && isValid(stored) ? stored : defaultValue;
    if (useCache) _cache[key] = resolved;
    return resolved;
  }

  Future<void> _saveInt(
    String key,
    int value,
    bool Function(int) isValid,
    String argumentName,
    String errorMessage,
  ) async {
    if (!isValid(value)) throw ArgumentError.value(value, argumentName);
    final preferences = await preferencesLoader();
    if (!await preferences.setInt(key, value)) throw StateError(errorMessage);
    if (_usesDefaultPreferences) _cache[key] = value;
  }

  Future<int> loadSpeedSteps() => _loadInt(_speedKey, 4, _validSpeedSteps);
  Future<void> saveSpeedSteps(int steps) =>
      _saveInt(_speedKey, steps, _validSpeedSteps, 'steps', '保存默认播放速度失败');
  Future<int> loadSeekSeconds() =>
      _loadInt(_seekKey, defaultSeekSeconds, _validSeekSeconds);
  Future<void> saveSeekSeconds(int seconds) =>
      _saveInt(_seekKey, seconds, _validSeekSeconds, 'seconds', '保存双击跳转时间失败');
  Future<int> loadQuality() =>
      _loadInt(_qualityKey, defaultQuality, _validQuality);
  Future<void> saveQuality(int quality) =>
      _saveInt(_qualityKey, quality, _validQuality, 'quality', '保存默认清晰度失败');
}
