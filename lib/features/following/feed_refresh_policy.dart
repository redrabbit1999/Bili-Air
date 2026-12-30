import '../../shared/author.dart';
import '../../shared/popular_video.dart';
import 'subscriptions.dart';

// 订阅缓存整理工具：提取每位作者的最新视频，并按缓存更新时间排序作者。
List<PopularVideo> latestVideos(
  List<Author> authors,
  Map<int, List<PopularVideo>> cache,
) {
  PopularVideo? newest(List<PopularVideo> videos) => videos
      .where((video) => video.isPaid != true)
      .fold<PopularVideo?>(
        null,
        (latest, video) =>
            latest == null || video.publishedAt > latest.publishedAt
            ? video
            : latest,
      );
  return [
    for (final author in authors)
      ?newest(cache[author.id] ?? const <PopularVideo>[]),
  ]..sort((a, b) => b.publishedAt.compareTo(a.publishedAt));
}

// 按最近视频更新时间升序排列作者，未缓存时间的作者优先，时间相同按 ID 稳定排序。
int compareAuthorUpdatedAt(FeedCache snapshot, Author a, Author b) {
  final first = snapshot.updatedAt[a.id], second = snapshot.updatedAt[b.id];
  if (first == null) return second == null ? a.id.compareTo(b.id) : -1;
  if (second == null) return 1;
  final order = first.compareTo(second);
  return order == 0 ? a.id.compareTo(b.id) : order;
}
