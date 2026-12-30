import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../errors/app_error.dart';
import '../../../shared/bilibili_client.dart';
import '../../../shared/components/page_title_scaffold.dart';
import '../../../shared/components/paged_content_list.dart';
import '../../../shared/components/paged_items_controller.dart';
import '../../../shared/components/paged_scroll.dart';
import '../../../shared/components/video_grid.dart';
import '../../../shared/popular_video.dart';
import '../../../theme/app_theme.dart';
import '../services/search_history.dart';
import '../services/search_service.dart';

part 'search_page_results.dart';
part 'search_page_suggestions.dart';

// 搜索页：聚焦空输入展示搜索历史，非空展示输入建议；提交后分页加载并合并作者投稿，支持风控重试、连续空页限制、空态与错误态。

const _maxEmptyPages = 3;
const _initialRetryDelay = Duration(seconds: 2),
    _maxRetryDelay = Duration(seconds: 30);
const _suggestionDebounceDelay = Duration(milliseconds: 250),
    _maxSuggestionCount = 10,
    _maxAuthorRiskRetries = 2;
const _emptyPageResult = PageResult<PopularVideo>(items: [], hasMore: false);
// 搜索框底部预留 16px 间距，下方结果网格顶部不再额外留白。
const _searchInset = EdgeInsets.fromLTRB(16, 4, 16, videoGridSectionSpacing);

class SearchPage extends StatefulWidget {
  const SearchPage({super.key, this.service = const SearchService()});
  final SearchService service;
  @override
  State<SearchPage> createState() => _SearchPageState();
}

// 搜索页状态基类：集中声明跨模块共享的字段、派生 getter 与跨 mixin 方法约定。
mixin _SearchPageBase on State<SearchPage> {
  final _keyword = TextEditingController(),
      _focusNode = FocusNode(),
      _scrollController = ScrollController();
  final _resultsKey = GlobalKey<PagedContentListState<PopularVideo>>();
  late final SearchHistory _history;
  late final PagedItemsController<PopularVideo> _paged;
  // 作者投稿合并、连续空页计数、风控重试与输入建议状态。
  final _authorVideos = <PopularVideo>[], _authorBvids = <String>{};
  int _emptyPageStreak = 0,
      _generation = 0,
      _pageRetryAttempts = 0,
      _authorAttempts = 0,
      _suggestionGeneration = 0;
  Timer? _pageRetryTimer, _authorTimer, _suggestionDebounce;
  bool _pageRetrying = false, _suggestionsLoading = false;
  List<String> _suggestions = const [];
  String _submittedKeyword = '';
  List<PopularVideo> get _videos => _authorVideos.isEmpty
      ? _paged.items
      : [
          ..._authorVideos,
          ..._paged.items.where((v) => !_authorBvids.contains(v.bvid)),
        ];
  // 仅在加载更多、加载失败或风控重试期间显示分页 footer；空闲时隐藏，避免其占位把网格底部挡在安全区上方。
  bool get _showPagingFooter =>
      _paged.loadingMore || _paged.moreError != null || _pageRetrying;
  void _dismissSuggestions();
  void _applyKeyword(String keyword);
  Future<void> _openVideo(PopularVideo video);
  Widget _panelTitle(String text);
}

class _SearchPageState extends State<SearchPage>
    with _SearchPageBase, _SearchPageResults, _SearchPageSuggestions {
  @override
  void initState() {
    super.initState();
    _history = bilibiliSearchHistory;
    _paged = PagedItemsController<PopularVideo>(
      fetchPage: _fetchBilibiliBatch,
      idOf: (v) => v.bvid,
      onReloadError: _onReloadError,
      onLoadMoreError: _onLoadMoreError,
    )..addListener(_onPagedChanged);
    _focusNode.addListener(_onFocusChanged);
    _history.addListener(_onHistoryChanged);
    unawaited(_history.load().catchError((_) {}));
  }

  @override
  void dispose() {
    _generation++;
    _suggestionGeneration++;
    _suggestionDebounce?.cancel();
    _authorTimer?.cancel();
    _pageRetryTimer?.cancel();
    _paged.removeListener(_onPagedChanged);
    _paged.dispose();
    _focusNode.removeListener(_onFocusChanged);
    _history.removeListener(_onHistoryChanged);
    _focusNode.dispose();
    _keyword.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onPagedChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  void _submit() {
    final keyword = _keyword.text.trim();
    if (keyword.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请输入搜索关键词')));
      return;
    }
    _clearSearchFocus();
    _startSearch(keyword);
    _runHistory(() => _history.record(keyword), '保存搜索历史');
  }

  // 清除搜索框及其相关的全局焦点，避免从播放页返回或下滑小窗时输入框重新获得焦点弹出键盘。
  void _clearSearchFocus() {
    _focusNode.unfocus();
    FocusManager.instance.primaryFocus?.unfocus();
  }

  // 进入播放页前主动释放搜索框焦点并暂时禁止其重新请求焦点，返回后下一帧恢复。
  @override
  Future<void> _openVideo(PopularVideo video) async {
    _clearSearchFocus();
    _focusNode.canRequestFocus = false;
    try {
      await context.push('/video/${video.bvid}', extra: video);
    } finally {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _focusNode.canRequestFocus = true;
        }
      });
    }
  }

  @override
  void _applyKeyword(String keyword) {
    _keyword.value = TextEditingValue(
      text: keyword,
      selection: TextSelection.collapsed(offset: keyword.length),
    );
    _submit();
  }

  @override
  Widget build(BuildContext context) => PageTitleScaffold(
    title: '搜索',
    centerTitle: false,
    body: _buildBody(context),
  );

  Widget _buildBody(BuildContext context) {
    final theme = Theme.of(context), colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: _searchInset,
          child: TextField(
            controller: _keyword,
            focusNode: _focusNode,
            textInputAction: TextInputAction.search,
            onChanged: _onKeywordChanged,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                onPressed: _submit,
                tooltip: '搜索',
                icon: const Icon(Icons.arrow_forward_rounded),
              ),
              filled: true,
              fillColor: colors.surfaceContainerHighest.withValues(alpha: 0.6),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ),
        Expanded(child: _buildContent(theme)),
      ],
    );
  }

  // 聚焦且输入为空时展示搜索历史面板；输入非空时展示输入建议，其余情况展示结果区。
  Widget _buildContent(ThemeData theme) => _focusNode.hasFocus
      ? TextFieldTapRegion(child: _buildPanel())
      : _buildResultsArea(theme);
}
