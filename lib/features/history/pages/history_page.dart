import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../errors/app_error.dart';
import '../../../shared/components/confirm_dialog.dart';
import '../../../shared/components/error_message.dart';
import '../../../shared/components/page_title_scaffold.dart';
import '../../../shared/components/video_grid.dart';
import '../playback_history.dart';

// 展示本地播放历史，支持跳转到视频和确认后清除历史记录。

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  late Future<void> _loading;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _loading = playbackHistory.load();
  }

  Future<void> _clear() async {
    if (_busy) return;
    final confirmed = await showConfirmDialog(
      context,
      title: '清除播放历史',
      content: '确定清除所有本地播放历史吗？此操作无法撤销。',
      confirmLabel: '清除',
    );
    if (!confirmed || !mounted) return;
    setState(() => _busy = true);
    try {
      await playbackHistory.clear();
      if (mounted) _message('清除播放历史成功');
    } catch (error) {
      AppError.from(error).log('清除播放历史');
      if (mounted) _message('清除播放历史失败，请重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final history = playbackHistory;
    return PageTitleScaffold(
      title: '播放历史',
      centerTitle: true,
      actions: [
        IconButton(
          tooltip: '清除播放历史',
          onPressed: _busy ? null : _clear,
          icon: const Icon(Icons.delete_outline),
        ),
      ],
      body: FutureBuilder<void>(
        future: _loading,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return ErrorMessage(
              message: '播放历史加载失败',
              onRetry: () => setState(() => _loading = history.load()),
            );
          }
          return ListenableBuilder(
            listenable: history,
            builder: (context, _) => history.videos.isEmpty
                ? const Center(child: Text('暂无播放历史'))
                : VideoGrid(
                    videos: history.videos,
                    bottomSafeArea: true,
                    onVideoTap: (video) =>
                        context.push('/video/${video.bvid}', extra: video),
                  ),
          );
        },
      ),
    );
  }
}
