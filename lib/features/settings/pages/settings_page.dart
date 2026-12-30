import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../errors/app_error.dart';
import '../../../shared/bilibili_client.dart';
import '../../../shared/cache/memory_cache_registry.dart';
import '../../../shared/components/confirm_dialog.dart';
import '../../../shared/components/page_title_scaffold.dart';
import '../../following/subscriptions.dart';
import '../playback_settings.dart';

// 设置页：展示播放设置、内容管理入口（订阅列表与播放历史），以及存储分区以统计和清理默认图片缓存与内存缓存。

// 统计默认图片缓存目录（libCachedImageData）下所有普通文件的总字节数，目录不存在或读取异常时返回 0。
Future<int> computeDefaultImageCacheSizeBytes() async {
  try {
    final dir = Directory(
      p.join((await getTemporaryDirectory()).path, 'libCachedImageData'),
    );
    if (!await dir.exists()) return 0;
    var total = 0;
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        try {
          total += await entity.length();
        } catch (_) {
          // 单个文件可能在统计期间被并发删除或不可读，跳过即可。
        }
      }
    }
    return total;
  } catch (_) {
    return 0;
  }
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final PlaybackSettings _settings = PlaybackSettings();
  int? _speed, _seekSeconds, _quality, _cacheBytes;
  bool _loading = true,
      _loadFailed = false,
      _busy = false,
      _clearingCache = false;
  @override
  void initState() {
    super.initState();
    _loadSettings();
    _loadCacheSize();
  }

  Future<void> _loadSettings() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final v = await Future.wait([
        _settings.loadSpeedSteps(),
        _settings.loadSeekSeconds(),
        _settings.loadQuality(),
      ]);
      if (mounted) {
        setState(() {
          _speed = v[0];
          _seekSeconds = v[1];
          _quality = v[2];
        });
      }
    } catch (error) {
      AppError.from(error).log('读取播放设置');
      if (mounted) setState(() => _loadFailed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save(
    Future<void> Function() save,
    VoidCallback onSaved,
    String label,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await save();
      if (mounted) setState(onSaved);
    } catch (error) {
      AppError.from(error).log(label);
      if (mounted) _message('$label失败，请重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadCacheSize() async {
    final total = await computeDefaultImageCacheSizeBytes();
    if (mounted) setState(() => _cacheBytes = total);
  }

  // 格式化缓存体积：小于 1 KB 显示字节，其余按 1024 进制保留一位小数。
  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    const units = ['KB', 'MB', 'GB'];
    var value = bytes / 1024, unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    return '${value.toStringAsFixed(1)} ${units[unit]}';
  }

  // 确认后依次清理内存缓存与默认图片缓存，仅清理运行时缓冲，不动用户数据。
  Future<void> _confirmClearCache() async {
    if (_clearingCache) return;
    final confirmed = await showConfirmDialog(
      context,
      title: '清理缓存',
      content: '将清理应用运行时产生的图片缓存，不影响订阅列表和播放历史。',
    );
    if (!confirmed || !mounted) return;
    setState(() => _clearingCache = true);
    try {
      PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      BilibiliClient.trimCache(clearAll: true);
      MemoryCacheRegistry.trimAll(clearAll: true);
      await DefaultCacheManager().emptyCache();
      final total = await computeDefaultImageCacheSizeBytes();
      if (!mounted) return;
      setState(() {
        _cacheBytes = total;
        _clearingCache = false;
      });
      _message('缓存已清理');
    } catch (error) {
      AppError.from(error).log('清理缓存');
      if (mounted) {
        setState(() => _clearingCache = false);
        _message('清理缓存失败，请重试');
      }
    }
  }

  void _message(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  // 设置项通用行：始终显示左侧图标，标题可换行，尾部控件保持在行内。
  Widget _settingRow(
    IconData icon,
    String title,
    Widget trailing, {
    double gap = 0,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    child: Row(
      children: [
        Icon(icon),
        const SizedBox(width: 16),
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        if (gap > 0) SizedBox(width: gap),
        trailing,
      ],
    ),
  );

  Widget _stepper(
    String decTip,
    String incTip,
    String value,
    VoidCallback? onDec,
    VoidCallback? onInc,
  ) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: decTip,
        onPressed: onDec,
        icon: const Icon(Icons.remove),
      ),
      Text(value),
      IconButton(
        tooltip: incTip,
        onPressed: onInc,
        icon: const Icon(Icons.add),
      ),
    ],
  );

  Widget _speedControl() {
    if (_loading) {
      return const SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(),
      );
    }
    if (_loadFailed) {
      return TextButton(onPressed: _loadSettings, child: const Text('重试'));
    }
    final speed = _speed!;
    void save(int d) => _save(
      () => _settings.saveSpeedSteps(speed + d),
      () => _speed = speed + d,
      '保存默认播放速度',
    );
    return _stepper(
      '降低默认播放速度',
      '提高默认播放速度',
      '${speed / 4}x',
      _busy || speed <= 2 ? null : () => save(-1),
      _busy || speed >= 16 ? null : () => save(1),
    );
  }

  Widget _seekControl() {
    if (_loading || _loadFailed) return const SizedBox.shrink();
    final seconds = _seekSeconds!;
    void save(int d) => _save(
      () => _settings.saveSeekSeconds(seconds + d),
      () => _seekSeconds = seconds + d,
      '保存双击跳转时间',
    );
    return _stepper(
      '减少双击跳转时间',
      '增加双击跳转时间',
      '$seconds秒',
      !_busy && seconds > PlaybackSettings.minSeekSeconds
          ? () => save(-5)
          : null,
      !_busy && seconds < PlaybackSettings.maxSeekSeconds
          ? () => save(5)
          : null,
    );
  }

  Widget _qualityControl() {
    if (_loading || _loadFailed) return const SizedBox.shrink();
    return PopupMenuButton<int>(
      tooltip: '选择默认清晰度',
      enabled: !_busy,
      onSelected: (quality) => _save(
        () => _settings.saveQuality(quality),
        () => _quality = quality,
        '保存默认清晰度',
      ),
      itemBuilder: (context) => [
        for (final preset in PlaybackSettings.qualityPresets)
          CheckedPopupMenuItem<int>(
            value: preset.$1,
            checked: _quality == preset.$1,
            child: Text(preset.$2),
          ),
      ],
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(PlaybackSettings.qualityLabel(_quality!)),
          const SizedBox(width: 2),
          const Icon(Icons.arrow_drop_down),
        ],
      ),
    );
  }

  Widget _section(String title, List<Widget> children) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        Material(
          color: theme.colorScheme.surfaceContainer,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: Column(children: children),
        ),
      ],
    );
  }

  Widget _linkTile(IconData icon, String title, VoidCallback onTap) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    trailing: const Icon(Icons.chevron_right),
    onTap: onTap,
  );

  Widget _cacheTrailing() => Text(
    _clearingCache
        ? '清理中…'
        : _cacheBytes == null
        ? '计算中…'
        : _formatBytes(_cacheBytes!),
  );

  // 设置页单栏居中布局内容：依次展示播放、内容管理（订阅列表与播放历史入口行）与存储清理入口，并提供分区容器。
  @override
  Widget build(BuildContext context) => PageTitleScaffold(
    title: '设置',
    centerTitle: true,
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            _section('播放', [
              _settingRow(
                Icons.speed_outlined,
                '默认播放速度',
                _speedControl(),
                gap: 4,
              ),
              const Divider(height: 1, indent: 16, endIndent: 16),
              _settingRow(Icons.forward_10, '双击跳转时间', _seekControl()),
              const Divider(height: 1, indent: 16, endIndent: 16),
              _settingRow(
                Icons.high_quality_outlined,
                '默认清晰度',
                _qualityControl(),
              ),
            ]),
            const SizedBox(height: 24),
            _section('内容管理', [
              _linkTile(
                Icons.people_outline,
                '订阅列表',
                () =>
                    context.push<void>('/subscriptions', extra: subscriptions),
              ),
              const Divider(height: 1, indent: 56, endIndent: 16),
              _linkTile(
                Icons.history_outlined,
                '播放历史',
                () => context.push<void>('/history'),
              ),
            ]),
            const SizedBox(height: 24),
            _section('存储', [
              ListTile(
                leading: const Icon(Icons.cleaning_services_outlined),
                title: const Text('清理缓存'),
                trailing: _cacheTrailing(),
                onTap: _clearingCache ? null : _confirmClearCache,
              ),
            ]),
          ],
        ),
      ),
    ),
  );
}
