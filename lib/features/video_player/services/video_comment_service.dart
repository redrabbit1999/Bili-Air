import 'dart:convert';

import '../../../shared/bilibili_client.dart';
import '../../../shared/json_helpers.dart';

// 定义只读视频评论模型与 B 站评论服务：获取主评论分页（含置顶与预览回复）及楼中楼回复分页。

// 评论排序方式：热门对应接口 mode=3，最新对应接口 mode=2。
enum CommentSort { hot, latest }

// 单条视频评论及其作者、点赞、回复概要与置顶标记。
class VideoComment {
  const VideoComment({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorAvatar,
    required this.content,
    required this.likes,
    required this.createdAt,
    required this.replyCount,
    required this.isTop,
    this.previewReplies = const [],
  });
  final int id;
  final int authorId;
  final String authorName;
  final String authorAvatar;
  final String content;
  final int likes;
  final DateTime? createdAt;
  final int replyCount;
  final bool isTop;
  final List<VideoComment> previewReplies;
}

// 主评论分页结果：包含总数、下一页游标与是否已到底部。
class CommentPage {
  const CommentPage({
    required this.items,
    required this.totalCount,
    required this.nextOffset,
    required this.isEnd,
  });
  final List<VideoComment> items;
  final int totalCount;
  final String? nextOffset;
  final bool isEnd;
  bool get hasMore => !isEnd && nextOffset != null && nextOffset!.isNotEmpty;
}

// 楼中楼回复分页结果：包含总数与当前页码、页大小。
class SubCommentPage {
  const SubCommentPage({
    required this.items,
    required this.totalCount,
    required this.pageNumber,
    required this.pageSize,
  });
  final List<VideoComment> items;
  final int totalCount;
  final int pageNumber;
  final int pageSize;
  bool get hasMore => pageNumber * pageSize < totalCount && items.isNotEmpty;
}

// 视频评论服务基类：声明主评论与回复分页获取接口，具体来源按需重写。
class VideoCommentService {
  const VideoCommentService();
  Future<CommentPage> fetchComments(
    String bvid, {
    CommentSort sort = CommentSort.hot,
    String? offset,
  }) => throw UnimplementedError();
  Future<SubCommentPage> fetchReplies(
    String bvid,
    int rootId, {
    int page = 1,
    int pageSize = 10,
  }) => throw UnimplementedError();
}

// 解析单条评论；缺少有效 rpid 或正文时返回 null，由调用方跳过无效条目。
VideoComment? _parseComment(Object? raw, {bool isTop = false}) {
  if (raw is! Map) return null;
  final id = asJsonInt(raw['rpid']);
  if (id == null || id <= 0) return null;
  final content = raw['content'];
  final message = content is Map ? content['message'] : null;
  if (message is! String) return null;
  final member = raw['member'] is Map ? raw['member'] as Map : const {};
  final replies = raw['replies'];
  final previewReplies = replies is List
      ? replies
            .map((item) => _parseComment(item))
            .whereType<VideoComment>()
            .toList()
      : <VideoComment>[];
  final ctime = asJsonInt(raw['ctime']);
  return VideoComment(
    id: id,
    authorId: asJsonInt(member['mid']) ?? 0,
    authorName: member['uname'] is String ? member['uname'] as String : '',
    authorAvatar: member['avatar'] is String
        ? httpsUrl(member['avatar'] as String)
        : '',
    content: message,
    likes: asJsonInt(raw['like']) ?? 0,
    createdAt: ctime != null && ctime > 0
        ? DateTime.fromMillisecondsSinceEpoch(ctime * 1000)
        : null,
    replyCount: asJsonInt(raw['rcount']) ?? 0,
    isTop: isTop,
    previewReplies: previewReplies,
  );
}

// 解析评论列表；非列表输入返回空列表，逐条跳过无效评论。
List<VideoComment> _parseComments(Object? raw, {bool isTop = false}) {
  if (raw is! List) return <VideoComment>[];
  final items = <VideoComment>[];
  for (final item in raw) {
    final comment = _parseComment(item, isTop: isTop);
    if (comment != null) items.add(comment);
  }
  return items;
}

class BilibiliVideoCommentService extends VideoCommentService {
  const BilibiliVideoCommentService({this.request});
  final BilibiliRequest? request;
  BilibiliClient get _client => BilibiliClient(request: request);

  @override
  Future<CommentPage> fetchComments(
    String bvid, {
    CommentSort sort = CommentSort.hot,
    String? offset,
  }) async {
    final aid = bilibiliAidFromBvid(bvid);
    if (aid == null) throw const FormatException('无效的视频编号');
    final firstPage = offset == null || offset.isEmpty;
    final paginationStr = jsonEncode({'offset': offset ?? ''});
    final raw = await _client.get(
      '/x/v2/reply/wbi/main',
      await _client.sign({
        'oid': '$aid',
        'type': '1',
        'mode': sort == CommentSort.hot ? '3' : '2',
        'pagination_str': paginationStr,
        'plat': '1',
        'web_location': '1315875',
        if (firstPage) 'seek_rpid': '',
      }),
      // 匿名会话 Cookie 中的 buvid3 会触发 B 站未登录评论截断，与 PipePipe 保持一致不携带会话 Cookie
      useSession: false,
    );
    final data = raw is Map
        ? Map<String, dynamic>.from(raw)
        : const <String, dynamic>{};
    final cursor = data['cursor'] is Map ? data['cursor'] as Map : const {};
    final pagination = cursor['pagination_reply'];
    final nextOffsetRaw = pagination is Map ? pagination['next_offset'] : null;
    final items = <VideoComment>[];
    final seenIds = <int>{};
    void appendAll(Iterable<VideoComment> comments) {
      for (final comment in comments) {
        if (seenIds.add(comment.id)) items.add(comment);
      }
    }

    // 首页先收集置顶评论与 UP 主置顶，再追加普通评论，按 rpid 去重避免重复展示。
    if (firstPage) {
      appendAll(_parseComments(data['top_replies'], isTop: true));
      final top = data['top'];
      if (top is Map) {
        final upper = top['upper'];
        if (upper is Map) {
          final comment = _parseComment(upper, isTop: true);
          if (comment != null) appendAll([comment]);
        } else if (upper is List) {
          appendAll(_parseComments(upper, isTop: true));
        }
      }
    }
    appendAll(_parseComments(data['replies']));
    return CommentPage(
      items: items,
      totalCount: asJsonInt(cursor['all_count']) ?? 0,
      nextOffset: nextOffsetRaw is String ? nextOffsetRaw : null,
      isEnd: cursor['is_end'] == true,
    );
  }

  @override
  Future<SubCommentPage> fetchReplies(
    String bvid,
    int rootId, {
    int page = 1,
    int pageSize = 10,
  }) async {
    final aid = bilibiliAidFromBvid(bvid);
    if (aid == null) throw const FormatException('无效的视频编号');
    final raw = await _client.get('/x/v2/reply/reply', {
      'oid': '$aid',
      'type': '1',
      'root': '$rootId',
      'pn': '$page',
      'ps': '$pageSize',
    });
    final data = raw is Map
        ? Map<String, dynamic>.from(raw)
        : const <String, dynamic>{};
    final pageInfo = data['page'] is Map ? data['page'] as Map : const {};
    return SubCommentPage(
      items: _parseComments(data['replies']),
      totalCount: asJsonInt(pageInfo['count']) ?? 0,
      pageNumber: asJsonInt(pageInfo['num']) ?? page,
      pageSize: asJsonInt(pageInfo['size']) ?? pageSize,
    );
  }
}

const bilibiliVideoCommentService = BilibiliVideoCommentService();
