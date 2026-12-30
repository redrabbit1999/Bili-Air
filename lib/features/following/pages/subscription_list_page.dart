import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../shared/author.dart';
import '../../../shared/components/author_avatar.dart';
import '../../../shared/components/error_message.dart';
import '../../../shared/components/page_title_scaffold.dart';
import '../subscriptions.dart';

// 以自适应网格展示本地订阅的作者及其加载状态。

class SubscriptionListPage extends StatefulWidget {
  const SubscriptionListPage({super.key, required this.store});
  final Subscriptions store;
  @override
  State<SubscriptionListPage> createState() => _SubscriptionListPageState();
}

class _SubscriptionListPageState extends State<SubscriptionListPage> {
  late Future<void> _loading = widget.store.load();

  @override
  void didUpdateWidget(covariant SubscriptionListPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.store != widget.store) _loading = widget.store.load();
  }

  Widget _emptyView(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.people_outline,
            size: 48,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          const Text('暂无订阅'),
          const SizedBox(height: 4),
          Text('前往作者页订阅喜欢的作者', style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }

  Widget _authorCard(BuildContext context, Author author) {
    final theme = Theme.of(context), radius = BorderRadius.circular(16);
    return Semantics(
      button: true,
      label: '查看${author.name}的主页',
      child: Material(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('subscription-author-${author.id}'),
          borderRadius: radius,
          onTap: () =>
              context.push<void>('/author/${author.id}', extra: author),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AuthorAvatar(url: author.avatar, radius: 32),
                const SizedBox(height: 10),
                Text(
                  author.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PageTitleScaffold(
    title: '订阅列表',
    body: FutureBuilder<void>(
      future: _loading,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return ErrorMessage(
            message: '订阅列表加载失败',
            onRetry: () => setState(() => _loading = widget.store.load()),
          );
        }
        return ListenableBuilder(
          listenable: widget.store,
          builder: (context, _) {
            final authors = widget.store.authors;
            if (authors.isEmpty) return _emptyView(context);
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 960),
                child: CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                        child: Text(
                          '已订阅 ${authors.length} 位作者',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 190,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          mainAxisExtent:
                              112 + MediaQuery.textScalerOf(context).scale(40),
                        ),
                        itemCount: authors.length,
                        itemBuilder: (context, index) =>
                            _authorCard(context, authors[index]),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ),
  );
}
