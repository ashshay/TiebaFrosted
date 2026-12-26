import '../core/html_text.dart';
import '../data/models.dart';

/// 看图器图片所属楼层与作者元数据。
class ViewerImageMeta {
  const ViewerImageMeta({
    this.postId = 0,
    this.floor = 0,
    this.authorName = '',
  });

  final int postId;
  final int floor;
  final String authorName;

  String get label {
    final parts = <String>[
      if (floor > 0) '$floor楼',
      if (authorName.trim().isNotEmpty) authorName.trim(),
    ];
    return parts.join(' · ');
  }

  bool get isValid => floor > 0 || authorName.trim().isNotEmpty;
}

/// 一条帖子里的图片按「楼层顺序」摊平：主楼在前，后面跟着各楼层。
///
/// 看图页拿这一份列表就能左右滑动连着看，不用再关心某张图原本在哪一层；
/// 列表里的节点和楼层内容里的是同一批实例，点图时按下标就能对上。
List<RichImageNode> imagesInPosts(Iterable<TiebaPost> posts) => [
  for (final post in posts) ...post.content.whereType<RichImageNode>(),
];

/// 与 [imagesInPosts] 一一对应的所属楼层/作者元数据列表。
List<ViewerImageMeta> imageMetasInPosts(Iterable<TiebaPost> posts) => [
  for (final post in posts)
    for (final _ in post.content.whereType<RichImageNode>())
      ViewerImageMeta(
        postId: post.id,
        floor: post.floor,
        authorName: post.author.displayName,
      ),
];

/// 楼中楼页的图片顺序：被点开的那层楼在前，后面跟着各条楼中楼。
///
/// 楼中楼里经常是「一层一张图」的接龙，按这个顺序摊平后，看图页左滑一下
/// 就是下一层楼的那张图。
List<RichImageNode> imagesInSubPosts(
  TiebaPost? parent,
  Iterable<TiebaSubPost> subPosts,
) => [
  if (parent != null) ...parent.content.whereType<RichImageNode>(),
  for (final sub in subPosts) ...sub.content.whereType<RichImageNode>(),
];

/// 把「某条内容里的第 [index] 张图」换算成整条帖子图片列表里的下标。
///
/// 内容里的图片节点和摊平列表里的是同一批实例，按身份找即可；万一找不到
/// 就退回 0，至少不会把用户丢到越界的位置。
int threadImageIndex(
  List<RichImageNode> all,
  List<RichImageNode> local,
  int index,
) {
  if (all.isEmpty || local.isEmpty) return 0;
  final target = local[index.clamp(0, local.length - 1)];
  for (var i = 0; i < all.length; i++) {
    if (identical(all[i], target)) return i;
  }
  final fallback = all.indexOf(target);
  return fallback >= 0 ? fallback : 0;
}

final RegExp _tiebaHashStem = RegExp(r'^[0-9a-f]{20,}$');
final RegExp _imageExtension = RegExp(r'\.(jpe?g|png|webp|gif|bmp|avif)$');

/// 提取图片节点用于跨接口去重的规范化标识集合。
///
/// 信息流卡片里的缩略图（`Media`）与帖内正文的楼层图（`PbContent`）往往走不同
/// CDN 域名、不同缩放路径或不同鉴权 query（如 `?tbpicau=...`），甚至扩展名
/// 一个是 `.webp` 一个是 `.jpg`，但末尾的图片文件哈希相同；这里同时产出
/// 「去协议与 query 的规范地址」与「贴吧图片文件主干」，确保同一张图能稳定匹配。
Set<String> imageIdentityKeys(RichImageNode image) {
  final keys = <String>{};
  for (final raw in [image.originUrl, image.url]) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) continue;
    final uri = Uri.tryParse(trimmed);
    if (uri == null || uri.path.isEmpty) {
      keys.add(trimmed.toLowerCase());
      continue;
    }
    final host = uri.host.toLowerCase();
    final path = uri.path.toLowerCase();
    keys.add('$host$path');

    final segments = [
      for (final seg in uri.pathSegments)
        if (seg.isNotEmpty) seg.toLowerCase(),
    ];
    if (segments.isEmpty) continue;
    final stem = segments.last.replaceFirst(_imageExtension, '');
    if (stem.isEmpty) continue;
    final isTiebaHost =
        host.contains('baidu.com') ||
        host.contains('bdimg.com') ||
        host.contains('bdstatic.com') ||
        host.contains('tiebapic');
    if (_tiebaHashStem.hasMatch(stem) ||
        (isTiebaHost && path.contains('/forum/'))) {
      keys.add('tieba-stem:$stem');
    }
  }
  return keys;
}

/// 动态页等未进帖场景的「整帖图片顺序加载器」。
///
/// 看图页打开时立刻展示卡片里已有的 [seedImages]（零等待、不闪跳），同时由本加载器
/// 从第 1 页起按楼层顺序拉取整条帖子的全部图片：
/// - 第 1 页中与卡片预览图重合的图片按 [imageIdentityKeys] 逐张抵消，不重复也不打乱位置；
/// - 同一帖子内跨页重叠的楼层按 postId 去重，主楼只计一次；
/// - 若连续若干页只有纯文字回复，自动向后扫描最多 [maxPagesPerBatch] 页，直到找到新图或到末页。
class ThreadImageFeedPager {
  ThreadImageFeedPager({
    required List<RichImageNode> seedImages,
    required Future<ThreadPageResult> Function(int page) fetchPage,
    this.maxPagesPerBatch = 5,
  }) : _fetchPage = fetchPage,
       _remainingSeedKeys = [
         for (final img in seedImages) imageIdentityKeys(img),
       ];

  final Future<ThreadPageResult> Function(int page) _fetchPage;
  final int maxPagesPerBatch;

  final List<Set<String>> _remainingSeedKeys;
  final Set<int> _seenPostIds = <int>{};
  bool _firstFloorConsumed = false;
  int _nextPage = 1;
  bool _hasMore = true;

  bool get hasMore => _hasMore;

  bool _consumeMatchingSeed(RichImageNode candidate) {
    if (_remainingSeedKeys.isEmpty) return false;
    final keys = imageIdentityKeys(candidate);
    if (keys.isEmpty) return false;
    for (var i = 0; i < _remainingSeedKeys.length; i++) {
      final seedKeys = _remainingSeedKeys[i];
      if (seedKeys.any(keys.contains)) {
        _remainingSeedKeys.removeAt(i);
        return true;
      }
    }
    return false;
  }

  Future<({List<RichImageNode> images, bool hasMore})> loadMore() async {
    for (var attempt = 0; attempt < maxPagesPerBatch; attempt++) {
      if (!_hasMore) break;
      final targetPage = _nextPage;
      final res = await _fetchPage(targetPage);

      final orderedPosts = <TiebaPost>[];
      if (!_firstFloorConsumed) {
        _firstFloorConsumed = true;
        TiebaPost? first = res.firstFloorPost;
        if (first == null) {
          for (final p in res.posts) {
            if (p.floor == 1) {
              first = p;
              break;
            }
          }
        }
        if (first != null && (first.id <= 0 || _seenPostIds.add(first.id))) {
          orderedPosts.add(first);
        }
      }
      for (final p in res.posts) {
        if (p.floor == 1) continue;
        if (p.id > 0 && !_seenPostIds.add(p.id)) continue;
        orderedPosts.add(p);
      }

      final pageImages = imagesInPosts(orderedPosts);
      final fresh = <RichImageNode>[];
      for (final img in pageImages) {
        if (targetPage == 1 && _consumeMatchingSeed(img)) {
          continue;
        }
        fresh.add(img);
      }
      // 卡片预览图全部来自首页/主楼，首轮核销完毕后清空剩余槽位，
      // 避免后续楼层恰好转发同图时被误去重。
      if (targetPage == 1) {
        _remainingSeedKeys.clear();
      }

      final loadedPage = res.page.currentPage > targetPage
          ? res.page.currentPage
          : targetPage;
      _nextPage = loadedPage + 1;
      if (targetPage > 1 && res.posts.isEmpty && res.firstFloorPost == null) {
        _hasMore = false;
      } else {
        _hasMore = res.page.hasMoreAfter(loadedPage);
      }

      if (fresh.isNotEmpty) {
        return (images: fresh, hasMore: _hasMore);
      }
    }
    return (images: const <RichImageNode>[], hasMore: _hasMore);
  }
}
