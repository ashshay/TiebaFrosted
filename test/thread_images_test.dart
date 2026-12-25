import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_frosted/core/device.dart';
import 'package:tieba_frosted/core/html_text.dart';
import 'package:tieba_frosted/data/api.dart';
import 'package:tieba_frosted/data/cookie_vault.dart';
import 'package:tieba_frosted/data/local_db.dart';
import 'package:tieba_frosted/data/media_saver.dart';
import 'package:tieba_frosted/data/models.dart';
import 'package:tieba_frosted/data/repo.dart';
import 'package:tieba_frosted/data/settings.dart';
import 'package:tieba_frosted/data/store.dart';
import 'package:tieba_frosted/data/tab_cache.dart';
import 'package:tieba_frosted/ui/chrome.dart';
import 'package:tieba_frosted/ui/localizations.dart';
import 'package:tieba_frosted/ui/pages/feed_page.dart';
import 'package:tieba_frosted/ui/pages/image_viewer_page.dart';
import 'package:tieba_frosted/ui/theme.dart';
import 'package:tieba_frosted/ui/thread_images.dart';
import 'package:tieba_frosted/ui/widgets/remote_image.dart';
import 'package:tieba_frosted/ui/widgets/rich_text.dart';

RichImageNode _img(String url) => RichImageNode(url: url, originUrl: '');

class _FeedPreviewRepo extends TiebaRepo {
  _FeedPreviewRepo({
    required super.api,
    required super.store,
    required super.settings,
    required super.db,
    required super.mediaSaver,
    required this.threads,
    required this.pages,
  });

  final List<TiebaThread> threads;
  final Map<int, ThreadPageResult> pages;
  final List<({int threadId, int page, bool recordHistory})> threadRequests = [];

  @override
  Future<List<TiebaThread>> getPersonalized({
    int loadType = 1,
    int page = 1,
  }) async => threads;

  @override
  Future<ThreadPageResult> getThreadPage({
    required int threadId,
    int page = 1,
    int postId = 0,
    bool seeLz = false,
    int sortType = 0,
    bool back = false,
    int forumId = 0,
    int lastPid = 0,
    bool mark = false,
    int jumpFloorNum = 0,
    bool recordHistory = true,
  }) async {
    threadRequests.add((
      threadId: threadId,
      page: page,
      recordHistory: recordHistory,
    ));
    return pages[page] ??
        const ThreadPageResult(
          thread: TiebaThread(id: 9527),
          forum: TiebaForum(),
          page: TiebaPageInfo(currentPage: 1, totalPage: 1, hasMore: false),
        );
  }
}

void main() {
  test('帖子图片按楼层顺序摊平：主楼在前，楼层随后', () {
    final a = _img('a');
    final b = _img('b');
    final c = _img('c');
    final posts = [
      TiebaPost(id: 1, floor: 1, content: [const RichTextNode('主楼'), a]),
      TiebaPost(id: 2, floor: 2, content: [b, const RichTextNode('二层')]),
      TiebaPost(id: 3, floor: 3, content: [c]),
    ];

    expect(imagesInPosts(posts), [a, b, c]);
  });

  test('楼中楼图片：被点开的楼层在前，楼中楼按顺序跟上', () {
    final parent = _img('parent');
    final s1 = _img('s1');
    final s2 = _img('s2');
    final parentPost = TiebaPost(id: 1, floor: 2, content: [parent]);
    final subs = [
      TiebaSubPost(id: 11, content: [s1]),
      const TiebaSubPost(id: 12, content: [RichTextNode('纯文字')]),      TiebaSubPost(id: 13, content: [s2]),
    ];

    expect(imagesInSubPosts(parentPost, subs), [parent, s1, s2]);
    expect(imagesInSubPosts(null, subs), [s1, s2]);
  });

  test('点某层第几张图能换算成整条帖子的下标', () {
    final a = _img('a');
    final b = _img('b');
    final c = _img('c');
    final all = [a, b, c];

    expect(threadImageIndex(all, [b], 0), 1);
    expect(threadImageIndex(all, [a, b, c], 2), 2);
    expect(threadImageIndex(all, [b], 9), 1, reason: '越界时夹到最后一张');
    expect(threadImageIndex(all, [_img('x')], 0), 0, reason: '对不上时退回第一张');
    expect(threadImageIndex(const [], const [], 0), 0);
  });

  group('动态页未进帖顺序浏览全帖图片', () {
    test('imageIdentityKeys 能将不同 CDN/缩略参数/扩展名的同一张贴吧图识别为同一张', () {
      const feedThumb = RichImageNode(
        url:
            'http://tiebapic.baidu.com/forum/w%3D580/sign=abc/0123456789abcdef0123456789abcdef01234567.webp?tbpicau=2026-12-25',
        originUrl: '',
      );
      const threadOrigin = RichImageNode(
        url:
            'https://imgsa.baidu.com/forum/w%3D720/sign=xyz/0123456789abcdef0123456789abcdef01234567.jpg?tbpicau=2026-12-26',
        originUrl:
            'https://imgsa.baidu.com/forum/pic/item/0123456789abcdef0123456789abcdef01234567.jpg?tbpicau=2026-12-26',
      );
      const other = RichImageNode(
        url:
            'https://imgsa.baidu.com/forum/pic/item/fedcba9876543210fedcba9876543210fedcba98.jpg',
        originUrl: '',
      );

      final feedKeys = imageIdentityKeys(feedThumb);
      final threadKeys = imageIdentityKeys(threadOrigin);
      final otherKeys = imageIdentityKeys(other);

      expect(feedKeys.any(threadKeys.contains), isTrue);
      expect(feedKeys.any(otherKeys.contains), isFalse);
    });

    test('按楼层顺序接续主楼剩余图与后续楼层图，自动跳过纯文字页并去重卡片预览图', () async {
      const hash1 = 'aaaaaaaaaaaaaaaaaaaaaaaa';
      const hash2 = 'bbbbbbbbbbbbbbbbbbbbbbbb';
      const hash3 = 'cccccccccccccccccccccccc';
      const hash4 = 'dddddddddddddddddddddddd';
      const hash5 = 'eeeeeeeeeeeeeeeeeeeeeeee';

      const seed1 = RichImageNode(
        url: 'http://tiebapic.baidu.com/forum/w%3D580/sign=1/$hash1.webp?t=1',
        originUrl: '',
      );
      const seed2 = RichImageNode(
        url: 'http://tiebapic.baidu.com/forum/w%3D580/sign=1/$hash2.webp?t=1',
        originUrl: '',
      );
      const pb1 = RichImageNode(
        url: 'https://imgsa.baidu.com/forum/pic/item/$hash1.jpg?t=2',
        originUrl: 'https://imgsa.baidu.com/forum/pic/item/$hash1.jpg',
      );
      const pb2 = RichImageNode(
        url: 'https://imgsa.baidu.com/forum/pic/item/$hash2.jpg?t=2',
        originUrl: 'https://imgsa.baidu.com/forum/pic/item/$hash2.jpg',
      );
      const pb3 = RichImageNode(
        url: 'https://imgsa.baidu.com/forum/pic/item/$hash3.jpg',
        originUrl: 'https://imgsa.baidu.com/forum/pic/item/$hash3.jpg',
      );
      const pb4 = RichImageNode(
        url: 'https://imgsa.baidu.com/forum/pic/item/$hash4.jpg',
        originUrl: 'https://imgsa.baidu.com/forum/pic/item/$hash4.jpg',
      );
      const pb5 = RichImageNode(
        url: 'https://imgsa.baidu.com/forum/pic/item/$hash5.jpg',
        originUrl: 'https://imgsa.baidu.com/forum/pic/item/$hash5.jpg',
      );

      final requestedPages = <int>[];
      final pager = ThreadImageFeedPager(
        seedImages: const [seed1, seed2],
        fetchPage: (page) async {
          requestedPages.add(page);
          if (page == 1) {
            return const ThreadPageResult(
              thread: TiebaThread(id: 1),
              forum: TiebaForum(),
              page: TiebaPageInfo(
                currentPage: 1,
                totalPage: 3,
                hasMore: true,
              ),
              firstFloorPost: TiebaPost(
                id: 101,
                floor: 1,
                content: [pb1, pb2, pb3],
              ),
              posts: [
                // 服务端同时把 1 楼塞进 posts 时也不应重复主楼图片。
                TiebaPost(id: 101, floor: 1, content: [pb1, pb2, pb3]),
                TiebaPost(id: 102, floor: 2, content: [RichTextNode('纯文字')]),
                TiebaPost(id: 103, floor: 3, content: [pb4]),
              ],
            );
          }
          if (page == 2) {
            return const ThreadPageResult(
              thread: TiebaThread(id: 1),
              forum: TiebaForum(),
              page: TiebaPageInfo(currentPage: 2, totalPage: 3, hasMore: true),
              posts: [
                // 跨页边界重复返回的 3 楼按 postId 去重。
                TiebaPost(id: 103, floor: 3, content: [pb4]),
                TiebaPost(id: 104, floor: 4, content: [RichTextNode('还是纯文字')]),
              ],
            );
          }
          return const ThreadPageResult(
            thread: TiebaThread(id: 1),
            forum: TiebaForum(),
            page: TiebaPageInfo(currentPage: 3, totalPage: 3, hasMore: false),
            posts: [
              // 第 3 页有人再次引用 pb1，不应被首页预览图误去重。
              TiebaPost(id: 105, floor: 5, content: [pb5, pb1]),
            ],
          );
        },
      );

      final firstBatch = await pager.loadMore();
      expect(requestedPages, [1]);
      expect(firstBatch.images, [pb3, pb4]);
      expect(firstBatch.hasMore, isTrue);

      final secondBatch = await pager.loadMore();
      expect(requestedPages, [1, 2, 3], reason: '第 2 页无新图应自动跨到第 3 页');
      expect(secondBatch.images, [pb5, pb1]);
      expect(secondBatch.hasMore, isFalse);
    });

    test('整帖只有卡片已有的预览图时，首轮加载后干净收尾无更多页', () async {
      const only = RichImageNode(
        url: 'https://tiebapic.baidu.com/forum/pic/item/onlypic.jpg',
        originUrl: '',
      );
      final pager = ThreadImageFeedPager(
        seedImages: const [only],
        fetchPage: (_) async => const ThreadPageResult(
          thread: TiebaThread(id: 1),
          forum: TiebaForum(),
          page: TiebaPageInfo(currentPage: 1, totalPage: 1, hasMore: false),
          firstFloorPost: TiebaPost(id: 1, floor: 1, content: [only]),
          posts: [
            TiebaPost(id: 2, floor: 2, content: [RichTextNode('沙发')]),
          ],
        ),
      );

      final batch = await pager.loadMore();
      expect(batch.images, isEmpty);
      expect(batch.hasMore, isFalse);
    });

    testWidgets('在动态页未点进帖子直接点卡片缩略图，可顺序浏览整帖多页图片且不记入浏览历史', (
      tester,
    ) async {
      TabSnapshotCache.instance.configureForTesting(() async => null);
      addTearDown(() => TabSnapshotCache.instance.configureForTesting(null));
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final settings = FrostedSettings(prefs);
      final db = LocalDb.inMemory();
      final store = FrostedStore(db: db, prefs: prefs, cookies: CookieVault());
      await store.init();
      final api = TiebaApi(
        device: TiebaDevice.ephemeral(),
        credentialProvider: () => (
          bduss: '',
          stoken: '',
          tbs: '',
          uid: '',
          zid: '',
          webCookie: '',
        ),
      );
      final mediaSaver = MediaSaver(Dio());

      const h1 = '111111111111111111111111';
      const h2 = '222222222222222222222222';
      const h3 = '333333333333333333333333';
      const h4 = '444444444444444444444444';

      const cardImg1 = RichImageNode(
        url: 'http://tiebapic.baidu.com/forum/w%3D580/sign=a/$h1.webp',
        originUrl: '',
        width: 300,
        height: 200,
      );
      const cardImg2 = RichImageNode(
        url: 'http://tiebapic.baidu.com/forum/w%3D580/sign=a/$h2.webp',
        originUrl: '',
        width: 300,
        height: 200,
      );
      const pbImg1 = RichImageNode(
        url: 'https://imgsa.baidu.com/forum/pic/item/$h1.jpg',
        originUrl: 'https://imgsa.baidu.com/forum/pic/item/$h1.jpg',
        width: 300,
        height: 200,
      );
      const pbImg2 = RichImageNode(
        url: 'https://imgsa.baidu.com/forum/pic/item/$h2.jpg',
        originUrl: 'https://imgsa.baidu.com/forum/pic/item/$h2.jpg',
        width: 300,
        height: 200,
      );
      const pbImg3 = RichImageNode(
        url: 'https://imgsa.baidu.com/forum/pic/item/$h3.jpg',
        originUrl: 'https://imgsa.baidu.com/forum/pic/item/$h3.jpg',
        width: 300,
        height: 200,
      );
      const pbImg4 = RichImageNode(
        url: 'https://imgsa.baidu.com/forum/pic/item/$h4.jpg',
        originUrl: 'https://imgsa.baidu.com/forum/pic/item/$h4.jpg',
        width: 300,
        height: 200,
      );

      const feedThreads = [
        TiebaThread(
          id: 9527,
          threadId: 9527,
          title: '动态页多图长帖',
          forumId: 77,
          forumName: '图拉丁',
          images: [cardImg1, cardImg2],
        ),
      ];
      await TabSnapshotCache.instance.saveFeedRec('guest', feedThreads);

      final repo = _FeedPreviewRepo(
        api: api,
        store: store,
        settings: settings,
        db: db,
        mediaSaver: mediaSaver,
        threads: feedThreads,
        pages: const {
          1: ThreadPageResult(
            thread: TiebaThread(id: 9527),
            forum: TiebaForum(id: 77, name: '图拉丁'),
            page: TiebaPageInfo(currentPage: 1, totalPage: 2, hasMore: true),
            firstFloorPost: TiebaPost(
              id: 1,
              floor: 1,
              content: [pbImg1, pbImg2, pbImg3],
            ),
            posts: [],
          ),
          2: ThreadPageResult(
            thread: TiebaThread(id: 9527),
            forum: TiebaForum(id: 77, name: '图拉丁'),
            page: TiebaPageInfo(currentPage: 2, totalPage: 2, hasMore: false),
            posts: [
              TiebaPost(id: 2, floor: 2, content: [pbImg4]),
            ],
          ),
        },
      );

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<LocalDb>.value(value: db),
            Provider<MediaSaver>.value(value: mediaSaver),
            Provider<TiebaRepo>.value(value: repo),
            ChangeNotifierProvider<FrostedSettings>.value(value: settings),
            ChangeNotifierProvider<FrostedStore>.value(value: store),
            ChangeNotifierProvider<ChromeController>(
              create: (_) => ChromeController(),
            ),
          ],
          child: PrismApp(
            theme: frostedTheme(
              brightness: Brightness.light,
              accentArgb: defaultAccent.toARGB32(),
            ),
            darkTheme: frostedTheme(
              brightness: Brightness.dark,
              accentArgb: defaultAccent.toARGB32(),
            ),
            localizationsDelegates: FrostedUiLocalizations.delegates,
            supportedLocales: const [Locale('zh', 'CN')],
            locale: const Locale('zh', 'CN'),
            builder: (context, child) => ViewScope(
              size: const Size(412, 915),
              isMobile: true,
              child: BottomInsetScope(
                inset: 0,
                child: child ?? const SizedBox.shrink(),
              ),
            ),
            home: const FeedPage(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('动态页多图长帖'), findsOneWidget);

      // 点击卡片里的第一张缩略图（未点进帖子详情页）。
      final firstThumb = find
          .descendant(
            of: find.byType(TiebaImageGrid),
            matching: find.byType(RemoteImage),
          )
          .first;
      await tester.tap(firstThumb);
      // RemoteImage 在测试中加载非空 URL 会持续渲染占位动画，改用固定步进推进转场与异步预拉。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(ImageViewerPage), findsOneWidget);
      expect(repo.threadRequests, isNotEmpty);
      expect(repo.threadRequests.first.threadId, 9527);
      expect(repo.threadRequests.first.page, 1);
      expect(
        repo.threadRequests.first.recordHistory,
        isFalse,
        reason: '未进入帖子只看图，不写入浏览历史',
      );
      // 首页卡片 2 张 + 第 1 页主楼剩余 1 张（已去重前 2 张）= 3 张；
      // 翻到第 2 张（索引 1 >= 3 - 2）后自动续拉第 2 页补上第 4 张。
      expect(find.text('1 / 3'), findsOneWidget);

      await tester.drag(
        find.byType(InteractiveViewer).last,
        const Offset(-300, 0),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('2 / 4'), findsOneWidget);
      expect(repo.threadRequests.map((e) => e.page), [1, 2]);

      await tester.drag(
        find.byType(InteractiveViewer).last,
        const Offset(-300, 0),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('3 / 4'), findsOneWidget);

      await tester.drag(
        find.byType(InteractiveViewer).last,
        const Offset(-300, 0),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('4 / 4'), findsOneWidget);
    });
  });
}
