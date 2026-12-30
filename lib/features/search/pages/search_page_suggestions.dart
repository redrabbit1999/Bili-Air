part of 'search_page.dart';

// 搜索页输入建议与搜索历史：焦点/输入监听、防抖建议请求、历史记录操作以及历史与建议共用面板 UI。

mixin _SearchPageSuggestions on _SearchPageBase {
  void _onFocusChanged() {
    if (!mounted) {
      return;
    }
    if (_focusNode.hasFocus) {
      setState(() {});
      final keyword = _keyword.text.trim();
      if (keyword.isNotEmpty) {
        _startSuggestions(keyword, immediate: true);
      }
      return;
    }
    _suggestionDebounce?.cancel();
    _suggestionGeneration++;
    setState(() => _suggestionsLoading = false);
  }

  void _onHistoryChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _onKeywordChanged(String value) =>
      _startSuggestions(value.trim(), immediate: false);

  // 立即请求或防抖获取搜索建议；空关键词只清空建议，不发起请求。
  void _startSuggestions(String keyword, {required bool immediate}) {
    _suggestionDebounce?.cancel();
    final generation = ++_suggestionGeneration;
    setState(() {
      _suggestions = const [];
      _suggestionsLoading = keyword.isNotEmpty;
    });
    if (keyword.isEmpty) {
      return;
    }
    if (immediate) {
      _fetchSuggestions(keyword, generation);
    } else {
      _suggestionDebounce = Timer(
        _suggestionDebounceDelay,
        () => _fetchSuggestions(keyword, generation),
      );
    }
  }

  Future<void> _fetchSuggestions(String keyword, int generation) async {
    var suggestions = const <String>[];
    try {
      suggestions = (await widget.service.fetchSuggestions(keyword))
          .take(_maxSuggestionCount)
          .toList();
    } catch (_) {}
    if (!mounted ||
        generation != _suggestionGeneration ||
        _keyword.text.trim() != keyword) {
      return;
    }
    setState(() {
      _suggestions = suggestions;
      _suggestionsLoading = false;
    });
  }

  @override
  void _dismissSuggestions() {
    _suggestionDebounce?.cancel();
    _suggestionGeneration++;
    _suggestions = const [];
    _suggestionsLoading = false;
  }

  void _runHistory(Future<void> Function() action, String operation) =>
      unawaited(
        action().catchError((Object error) {
          AppError.from(error).log(operation);
        }),
      );
  void _removeHistory(String keyword) =>
      _runHistory(() => _history.remove(keyword), '移除搜索历史');
  void _clearHistory() => _runHistory(_history.clear, '清空搜索历史');

  // 搜索历史与输入建议共用面板外壳与列表样式，仅头部、空态和行操作不同。
  Widget _buildPanel() {
    final history = _history.keywords, isHistory = _keyword.text.trim().isEmpty;
    final header = isHistory
        ? Row(
            children: [
              Expanded(child: _panelTitle('搜索历史')),
              TextButton(
                onPressed: history.isEmpty ? null : _clearHistory,
                child: const Text('清空'),
              ),
            ],
          )
        : SizedBox(
            height: 40,
            child: Align(
              alignment: Alignment.centerLeft,
              child: _panelTitle('搜索建议'),
            ),
          );
    final Widget body = isHistory
        ? (history.isEmpty
              ? _panelHint(Icons.history_rounded, '暂无搜索历史')
              : _panelList(
                  history,
                  (item) => _panelRow(
                    Icons.history_rounded,
                    item,
                    () => _applyKeyword(item),
                    IconButton(
                      onPressed: () => _removeHistory(item),
                      tooltip: '删除历史记录',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 36,
                        minHeight: 36,
                      ),
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                  ),
                ))
        : _suggestionsLoading && _suggestions.isEmpty
        ? const Center(
            child: SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          )
        : _suggestions.isEmpty
        ? _panelHint(Icons.keyboard_return_rounded, '输入关键词后回车搜索')
        : _panelList(
            _suggestions,
            (item) => _panelRow(
              Icons.search_rounded,
              item,
              () => _applyKeyword(item),
            ),
          );
    return TextFieldTapRegion(child: _panelShell(header, body));
  }

  @override
  Widget _panelTitle(String text) => Text(
    text,
    style: Theme.of(context).textTheme.titleMedium?.copyWith(
      fontSize: AppTheme.sectionTitleSize,
      fontWeight: FontWeight.w500,
    ),
  );
  Widget _panelShell(Widget header, Widget child) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        const SizedBox(height: 4),
        Expanded(child: child),
      ],
    ),
  );
  Widget _panelList<T>(List<T> items, Widget Function(T item) build) =>
      ListView.separated(
        padding: const EdgeInsets.only(bottom: 16),
        itemCount: items.length,
        separatorBuilder: (context, index) => const SizedBox(height: 8),
        itemBuilder: (context, index) => build(items[index]),
      );

  Widget _panelRow(
    IconData icon,
    String text,
    VoidCallback onTap, [
    Widget? trailing,
  ]) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    final pad = trailing == null
        ? const EdgeInsets.all(12)
        : const EdgeInsets.fromLTRB(12, 6, 4, 6);
    return Material(
      color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: pad,
          child: Row(
            children: [
              Icon(
                icon,
                size: 20,
                color: colors.onSurface.withValues(alpha: 0.65),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              ?trailing,
            ],
          ),
        ),
      ),
    );
  }

  Widget _panelHint(IconData icon, String text) {
    final theme = Theme.of(context),
        color = theme.colorScheme.onSurface.withValues(alpha: 0.6);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 32, color: color),
          const SizedBox(height: 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}
