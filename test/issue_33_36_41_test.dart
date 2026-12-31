import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_frosted/app.dart';
import 'package:tieba_frosted/core/device.dart';
import 'package:tieba_frosted/data/api.dart';
import 'package:tieba_frosted/data/cookie_vault.dart';
import 'package:tieba_frosted/data/local_db.dart';
import 'package:tieba_frosted/data/media_saver.dart';
import 'package:tieba_frosted/data/models.dart';
import 'package:tieba_frosted/data/repo.dart';
import 'package:tieba_frosted/data/settings.dart';
import 'package:tieba_frosted/data/store.dart';
import 'package:tieba_frosted/data/tab_cache.dart';
import 'package:tieba_frosted/data/updater.dart';
import 'package:tieba_frosted/ui/chrome.dart';
import 'package:tieba_frosted/ui/localizations.dart';
import 'package:tieba_frosted/ui/pages/feed_page.dart';
import 'package:tieba_frosted/ui/pages/forum_page.dart';
import 'package:tieba_frosted/ui/pages/home_page.dart';
import 'package:tieba_frosted/ui/theme.dart';
import 'package:tieba_frosted/ui/widgets/common.dart';

class _ForumGuideAdapter implements HttpClientAdapter {
  _ForumGuideAdapter({required this.handler});

  final FutureOr<String> Function(Map<String, String> params, int pageNo)
  handler;
  final List<Map<String, String>> capturedParams = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final raw = options.data?.toString() ?? '';
    final params = Uri.splitQueryString(raw);
    capturedParams.add(params);
    final pageNo = int.tryParse(params['page_no'] ?? '') ?? 1;
    final body = await handler(params, pageNo);
    return ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeForumRepo extends TiebaRepo {
  _FakeForumRepo({
    required super.api,
    required super.store,
    required super.settings,
    required super.db,
    required super.mediaSaver,
    required this.onGetForumPage,
    required this.onGetByIds,
  });

  final Future<ForumPageResult> Function(int page, int sortType) onGetForumPage;
  final Future<List<TiebaThread>> Function(List<int> ids) onGetByIds;
  final List<List<int>> byIdCalls = [];

  @override
  Future<ForumPageResult> getForumPage({
    required String forumName,
    int page = 1,
    int loadType = 1,
    int sortType = 0,
    int? goodClassifyId,
  }) => onGetForumPage(page, sortType);

  @override
  Future<List<TiebaThread>> getForumThreadsByIds({
    required int forumId,
    required String forumName,
    required List<int> threadIds,
    int page = 1,
    int sortType = 0,
  }) {
    byIdCalls.add(List<int>.from(threadIds));
    return onGetByIds(threadIds);
  }

  @override
  Future<List<FollowedForum>> getFollowedForums({bool applyPins = true}) async =>
      const [];

  @override
  Future<List<TiebaThread>> getPersonalized({
    int loadType = 1,
    int page = 1,
  }) async => const [];
}

Future<({FrostedSettings settings, FrostedStore store, LocalDb db, TiebaApi api})>
_makeBaseEnv({Map<String, Object> prefsSeed = const {}}) async {
  SharedPreferences.setMockInitialValues({
    'v2_welcome_shown': true,
    'v2_star_asked': true,
    'community_group_prompt_seen': true,
    ...prefsSeed,
  });
  final prefs = await SharedPreferences.getInstance();
  final settings = FrostedSettings(prefs);
  final db = LocalDb.inMemory();
  final store = FrostedStore(db: db, prefs: prefs, cookies: CookieVault());
  await store.init();
  final api = TiebaApi(
    device: TiebaDevice.ephemeral(),
    credentialProvider: () => (
      bduss: 'fake-bduss',
      stoken: 'fake-stoken',
      tbs: 'fake-tbs',
      uid: '1001',
      zid: '',
      webCookie: '',
    ),
  );
  return (settings: settings, store: store, db: db, api: api);
}

void main() {
  group('Issue #41：forumGuide 分页与 call_from=3', () {
    test('发送 call_from=3 且能突破 200 个关注吧拉完多页并去重', () async {
      final adapter = _ForumGuideAdapter(
        handler: (params, pageNo) {
          final start = (pageNo - 1) * 50 + 1;
          final count = pageNo < 6 ? 50 : 25;
          final items = <Map<String, Object>>[
            // 第 2 页开头故意塞一条与第 1 页末重复的吧，校验跨页去重。
            if (pageNo == 2)
              {
                'forum_id': 50,
                'forum_name': '贴吧50',
                'level_id': 5,
                'is_sign': 0,
              },
            for (var i = 0; i < count; i++)
              {
                'forum_id': start + i,
                'forum_name': '贴吧${start + i}',
                'level_id': (start + i) % 18 + 1,
                'is_sign': (start + i) % 2,
              },
          ];
          // 混用布尔与整数格式的 like_forum_has_more。
          final Object hasMore = pageNo == 6
              ? false
              : (pageNo.isEven ? true : 1);
          return jsonEncode({
            'error_code': '0',
            'like_forum_has_more': hasMore,
            'like_forum': items,
          });
        },
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final api = TiebaApi(
        device: TiebaDevice.ephemeral(),
        dio: dio,
        credentialProvider: () => (
          bduss: 'fake-bduss',
          stoken: 'fake-stoken',
          tbs: 'fake-tbs',
          uid: '1001',
          zid: '',
          webCookie: '',
        ),
      );

      final forums = await api.followedForums();
      expect(forums.length, 275);
      expect(adapter.capturedParams.length, 6);
      for (final p in adapter.capturedParams) {
        expect(p['call_from'], '3');
        expect(p['res_num'], '50');
        expect(p['sort_type'], '3');
      }
      expect(forums.map((e) => e.forumId).toSet().length, 275);
    });

    test('第 1 页返回空或全部重复时立即停止，不死循环', () async {
      final adapter = _ForumGuideAdapter(
        handler: (params, pageNo) => jsonEncode({
          'error_code': '0',
          'like_forum_has_more': true,
          'like_forum': pageNo == 1
              ? [
                  {'forum_id': 1, 'forum_name': '唯一吧', 'level_id': 1},
                ]
              : [
                  {'forum_id': 1, 'forum_name': '唯一吧', 'level_id': 1},
                ],
        }),
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final api = TiebaApi(
        device: TiebaDevice.ephemeral(),
        dio: dio,
        credentialProvider: () => (
          bduss: 'fake-bduss',
          stoken: 'fake-stoken',
          tbs: 'fake-tbs',
          uid: '1001',
          zid: '',
          webCookie: '',
        ),
      );

      final forums = await api.followedForums();
      expect(forums.length, 1);
      expect(adapter.capturedParams.length, 2);
    });
  });

  group('Issue #36：吧内最新分栏自动补拉 pending 与并发保护', () {
    testWidgets('frs/page 仅返回置顶帖时自动补拉 thread_id_list，无需滚动即可看到正文帖', (
      tester,
    ) async {
      final env = await _makeBaseEnv();
      final repo = _FakeForumRepo(
        api: env.api,
        store: env.store,
        settings: env.settings,
        db: env.db,
        mediaSaver: MediaSaver(Dio()),
        onGetForumPage: (page, sortType) async => ForumPageResult(
          forum: const TiebaForum(id: 3187062, name: '漫画交易'),
          page: const TiebaPageInfo(currentPage: 1, totalPage: 2, hasMore: true),
          threads: const [
            TiebaThread(
              id: 1,
              threadId: 1,
              title: '置顶公告一',
              isTop: true,
              forumName: '漫画交易',
            ),
            TiebaThread(
              id: 2,
              threadId: 2,
              title: '置顶公告二',
              isTop: true,
              forumName: '漫画交易',
            ),
          ],
          threadIds: [for (var i = 100; i < 160; i++) i],
        ),
        onGetByIds: (ids) async => [
          for (var i = 0; i < 8; i++)
            TiebaThread(
              id: ids[i],
              threadId: ids[i],
              title: '补拉帖子 #${ids[i]}',
              forumName: '漫画交易',
            ),
        ],
      );

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<LocalDb>.value(value: env.db),
            Provider<MediaSaver>.value(value: MediaSaver(Dio())),
            Provider<TiebaRepo>.value(value: repo),
            ChangeNotifierProvider<FrostedSettings>.value(value: env.settings),
            ChangeNotifierProvider<FrostedStore>.value(value: env.store),
            ChangeNotifierProvider<ChromeController>(
              create: (_) => ChromeController(),
            ),
          ],
          child: PrismApp(
            theme: frostedTheme(
              brightness: Brightness.light,
              accentArgb: defaultAccent.toARGB32(),
            ),
            localizationsDelegates: FrostedUiLocalizations.delegates,
            supportedLocales: const [Locale('zh', 'CN')],
            locale: const Locale('zh', 'CN'),
            builder: (context, child) => ViewScope(
              size: const Size(412, 915),
              isMobile: true,
              child: child ?? const SizedBox.shrink(),
            ),
            home: const ForumPage(forumName: '漫画交易'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(repo.byIdCalls.length, 1);
      expect(repo.byIdCalls.first.length, 30);
      expect(find.text('置顶公告一'), findsOneWidget);
      expect(find.text('补拉帖子 #100'), findsOneWidget);
    });

    testWidgets('刷新触发新请求后，迟到的旧响应不会覆盖新列表', (tester) async {
      final env = await _makeBaseEnv();
      final firstCompleter = Completer<ForumPageResult>();
      var calls = 0;
      final repo = _FakeForumRepo(
        api: env.api,
        store: env.store,
        settings: env.settings,
        db: env.db,
        mediaSaver: MediaSaver(Dio()),
        onGetForumPage: (page, sortType) {
          calls++;
          if (calls == 1) return firstCompleter.future;
          return Future.value(
            const ForumPageResult(
              forum: TiebaForum(id: 3187062, name: '漫画交易'),
              page: TiebaPageInfo(currentPage: 1, totalPage: 1, hasMore: false),
              threads: [
                TiebaThread(
                  id: 200,
                  threadId: 200,
                  title: '新响应帖子',
                  forumName: '漫画交易',
                ),
              ],
            ),
          );
        },
        onGetByIds: (_) async => const [],
      );

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<LocalDb>.value(value: env.db),
            Provider<MediaSaver>.value(value: MediaSaver(Dio())),
            Provider<TiebaRepo>.value(value: repo),
            ChangeNotifierProvider<FrostedSettings>.value(value: env.settings),
            ChangeNotifierProvider<FrostedStore>.value(value: env.store),
            ChangeNotifierProvider<ChromeController>(
              create: (_) => ChromeController(),
            ),
          ],
          child: PrismApp(
            theme: frostedTheme(
              brightness: Brightness.light,
              accentArgb: defaultAccent.toARGB32(),
            ),
            localizationsDelegates: FrostedUiLocalizations.delegates,
            supportedLocales: const [Locale('zh', 'CN')],
            locale: const Locale('zh', 'CN'),
            builder: (context, child) => ViewScope(
              size: const Size(412, 915),
              isMobile: true,
              child: child ?? const SizedBox.shrink(),
            ),
            home: const ForumPage(forumName: '漫画交易'),
          ),
        ),
      );
      await tester.pump();
      // 点击右下角悬浮刷新按钮发起第 2 次请求。
      await tester.tap(find.bySemanticsLabel('刷新'));
      await tester.pumpAndSettle();
      expect(find.text('新响应帖子'), findsOneWidget);

      // 迟到的第 1 次响应完成：必须被 loadGen 丢弃。
      firstCompleter.complete(
        const ForumPageResult(
          forum: TiebaForum(id: 3187062, name: '漫画交易'),
          page: TiebaPageInfo(currentPage: 1, totalPage: 1, hasMore: false),
          threads: [
            TiebaThread(
              id: 100,
              threadId: 100,
              title: '旧响应帖子',
              forumName: '漫画交易',
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('新响应帖子'), findsOneWidget);
      expect(find.text('旧响应帖子'), findsNothing);
    });
  });

  group('Issue #33：后台 Tab 的 TickerMode 隔离与短列表栏位恢复', () {
    testWidgets('FrostedShell 中非当前 Tab 的 TickerMode 为 false，且后台动态页不会隐藏首页顶/底栏', (
      tester,
    ) async {
      TabSnapshotCache.instance.configureForTesting(() async => null);
      addTearDown(() => TabSnapshotCache.instance.configureForTesting(null));
      SharedPreferences.setMockInitialValues({
        'v2_welcome_shown': true,
        'v2_star_asked': true,
        'community_group_prompt_seen': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final settings = FrostedSettings(prefs);
      final db = LocalDb.inMemory();
      await db.upsertAccount(
        const AccountRecord(
          uid: '1001',
          name: 'u',
          nameShow: 'u',
          portrait: '',
          bduss: 'bduss',
          stoken: 'stoken',
          tbs: 'tbs',
          cookie: 'BDUSS=bduss',
        ),
      );
      final store = FrostedStore(db: db, prefs: prefs, cookies: CookieVault());
      await store.init();
      await TabSnapshotCache.instance.saveFollowedForums('1001', const [
        FollowedForum(forumId: 1, forumName: '太虚', levelId: 10, isSign: true),
      ]);
      await TabSnapshotCache.instance.saveFeedRec('1001', [
        for (var i = 0; i < 20; i++)
          TiebaThread(
            id: 5000 + i,
            threadId: 5000 + i,
            title: '后台推荐帖 #$i',
            forumName: '显卡',
          ),
      ]);
      final dio = Dio()
        ..httpClientAdapter = _ForumGuideAdapter(
          handler: (_, _) => '{"error_code":"0"}',
        );
      final api = TiebaApi(
        device: TiebaDevice.ephemeral(),
        dio: dio,
        credentialProvider: () => (
          bduss: store.bduss,
          stoken: store.stoken,
          tbs: store.tbs,
          uid: store.uid,
          zid: store.zid,
          webCookie: store.webCookie,
        ),
      );
      final updater = FrostedUpdater(prefs);
      final mediaSaver = MediaSaver(dio);
      final repo = _FakeForumRepo(
        api: api,
        store: store,
        settings: settings,
        db: db,
        mediaSaver: mediaSaver,
        onGetForumPage: (_, _) async => const ForumPageResult(
          forum: TiebaForum(),
          page: TiebaPageInfo(),
        ),
        onGetByIds: (_) async => const [],
      );

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        TiebaFrostedApp(
          settings: settings,
          store: store,
          db: db,
          mediaSaver: mediaSaver,
          repo: repo,
          updater: updater,
        ),
      );
      await tester.pumpAndSettle();

      final homeCtx = tester.element(find.byType(HomePage));
      final chrome = Provider.of<ChromeController>(homeCtx, listen: false);
      final feedFinder = find.byType(FeedPage, skipOffstage: false);
      expect(feedFinder, findsOneWidget);
      final feedCtx = tester.element(feedFinder);
      expect(
        TickerMode.valuesOf(feedCtx).enabled,
        isFalse,
        reason: '首页激活时后台 FeedPage 的 TickerMode 必须为 false',
      );

      // 模拟后台 FeedPage 列表触发滚动（例如续看恢复或自动刷新回顶）。
      final feedList = find.descendant(
        of: feedFinder,
        matching: find.byType(ListView, skipOffstage: false),
      );
      final scrollable = tester.widget<ListView>(feedList).controller!;
      scrollable.jumpTo(500);
      await tester.pump();
      expect(chrome.hidden, isFalse);
    });

    testWidgets('ChromeScrollListener 在列表不足一屏时自动恢复隐藏的栏位', (tester) async {
      var hidden = true;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ChromeScrollListener(
            onHiddenChanged: (value) => hidden = value,
            child: ListView(
              children: const [SizedBox(height: 120, child: Text('short'))],
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(hidden, isFalse);
    });
  });

  group('吧内热门分栏与默认排序', () {
    testWidgets('点选「热门」请求 sortType=3，小吧无热门分区时按热度兜底排序', (
      tester,
    ) async {
      final env = await _makeBaseEnv();
      final requestedSorts = <int>[];
      final repo = _FakeForumRepo(
        api: env.api,
        store: env.store,
        settings: env.settings,
        db: env.db,
        mediaSaver: MediaSaver(Dio()),
        onGetForumPage: (page, sortType) async {
          requestedSorts.add(sortType);
          if (sortType == 3) {
            // 模拟无服务端 1:13 热门分区的小吧：返回普通列表，校验按热度重排
            return const ForumPageResult(
              forum: TiebaForum(id: 100, name: '小众测试'),
              page: TiebaPageInfo(currentPage: 1, totalPage: 1, hasMore: false),
              navTabs: [ForumTab(tabId: 1, tabType: 14, tabName: '最新')],
              threads: [
                TiebaThread(
                  id: 10,
                  threadId: 10,
                  title: '冷门帖',
                  forumName: '小众测试',
                  replyNum: 1,
                  agree: TiebaAgree(agreeNum: 0),
                ),
                TiebaThread(
                  id: 20,
                  threadId: 20,
                  title: '高赞热帖',
                  forumName: '小众测试',
                  replyNum: 50,
                  agree: TiebaAgree(agreeNum: 200),
                ),
              ],
            );
          }
          return const ForumPageResult(
            forum: TiebaForum(id: 100, name: '小众测试'),
            page: TiebaPageInfo(currentPage: 1, totalPage: 1, hasMore: false),
            navTabs: [ForumTab(tabId: 1, tabType: 14, tabName: '最新')],
            threads: [
              TiebaThread(
                id: 1,
                threadId: 1,
                title: '最新普通帖',
                forumName: '小众测试',
              ),
            ],
          );
        },
        onGetByIds: (_) async => const [],
      );

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<LocalDb>.value(value: env.db),
            Provider<MediaSaver>.value(value: MediaSaver(Dio())),
            Provider<TiebaRepo>.value(value: repo),
            ChangeNotifierProvider<FrostedSettings>.value(value: env.settings),
            ChangeNotifierProvider<FrostedStore>.value(value: env.store),
            ChangeNotifierProvider<ChromeController>(
              create: (_) => ChromeController(),
            ),
          ],
          child: PrismApp(
            theme: frostedTheme(
              brightness: Brightness.light,
              accentArgb: defaultAccent.toARGB32(),
            ),
            localizationsDelegates: FrostedUiLocalizations.delegates,
            supportedLocales: const [Locale('zh', 'CN')],
            locale: const Locale('zh', 'CN'),
            builder: (context, child) => ViewScope(
              size: const Size(412, 915),
              isMobile: true,
              child: child ?? const SizedBox.shrink(),
            ),
            home: const ForumPage(forumName: '小众测试'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(requestedSorts, [0]);
      expect(find.text('热门'), findsOneWidget);

      await tester.tap(find.text('热门'));
      await tester.pumpAndSettle();
      expect(requestedSorts, [0, 3]);
      final hotY = tester.getTopLeft(find.text('高赞热帖')).dy;
      final coldY = tester.getTopLeft(find.text('冷门帖')).dy;
      expect(hotY, lessThan(coldY));
    });

    testWidgets('defaultSortType=2 时进入贴吧默认直达「热门」并请求 sortType=3', (
      tester,
    ) async {
      final env = await _makeBaseEnv();
      await env.settings.setDefaultSortType(2);
      final requestedSorts = <int>[];
      final repo = _FakeForumRepo(
        api: env.api,
        store: env.store,
        settings: env.settings,
        db: env.db,
        mediaSaver: MediaSaver(Dio()),
        onGetForumPage: (page, sortType) async {
          requestedSorts.add(sortType);
          return const ForumPageResult(
            forum: TiebaForum(id: 200, name: '显卡'),
            page: TiebaPageInfo(currentPage: 1, totalPage: 2, hasMore: true),
            navTabs: [
              ForumTab(tabId: 1, tabType: 13, tabName: '热门'),
              ForumTab(tabId: 503, tabType: 14, tabName: '最新'),
            ],
            threads: [
              TiebaThread(
                id: 30,
                threadId: 30,
                title: '显卡吧热门帖',
                forumName: '显卡',
              ),
            ],
          );
        },
        onGetByIds: (_) async => const [],
      );

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<LocalDb>.value(value: env.db),
            Provider<MediaSaver>.value(value: MediaSaver(Dio())),
            Provider<TiebaRepo>.value(value: repo),
            ChangeNotifierProvider<FrostedSettings>.value(value: env.settings),
            ChangeNotifierProvider<FrostedStore>.value(value: env.store),
            ChangeNotifierProvider<ChromeController>(
              create: (_) => ChromeController(),
            ),
          ],
          child: PrismApp(
            theme: frostedTheme(
              brightness: Brightness.light,
              accentArgb: defaultAccent.toARGB32(),
            ),
            localizationsDelegates: FrostedUiLocalizations.delegates,
            supportedLocales: const [Locale('zh', 'CN')],
            locale: const Locale('zh', 'CN'),
            builder: (context, child) => ViewScope(
              size: const Size(412, 915),
              isMobile: true,
              child: child ?? const SizedBox.shrink(),
            ),
            home: const ForumPage(forumName: '显卡'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(requestedSorts, [3]);
      expect(find.text('显卡吧热门帖'), findsOneWidget);
    });

    testWidgets('Issue #50-1：点击贴吧页右下角刷新按钮后自动回到列表顶部', (tester) async {
      final env = await _makeBaseEnv();
      var loadCount = 0;
      final repo = _FakeForumRepo(
        api: env.api,
        store: env.store,
        settings: env.settings,
        db: env.db,
        mediaSaver: MediaSaver(Dio()),
        onGetForumPage: (page, sortType) async {
          loadCount++;
          return ForumPageResult(
            forum: const TiebaForum(id: 201, name: '高通'),
            page: const TiebaPageInfo(currentPage: 1, totalPage: 1, hasMore: false),
            navTabs: const [
              ForumTab(tabId: 1, tabType: 13, tabName: '热门'),
              ForumTab(tabId: 503, tabType: 14, tabName: '最新'),
            ],
            threads: [
              for (var i = 0; i < 20; i++)
                TiebaThread(
                  id: 1000 + i,
                  threadId: 1000 + i,
                  title: '帖子标题 $i',
                  abstractText: '摘要内容用于撑高卡片列表以便测试滚动与刷新回顶',
                  forumName: '高通',
                ),
            ],
          );
        },
        onGetByIds: (_) async => const [],
      );

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<LocalDb>.value(value: env.db),
            Provider<MediaSaver>.value(value: MediaSaver(Dio())),
            Provider<TiebaRepo>.value(value: repo),
            ChangeNotifierProvider<FrostedSettings>.value(value: env.settings),
            ChangeNotifierProvider<FrostedStore>.value(value: env.store),
            ChangeNotifierProvider<ChromeController>(
              create: (_) => ChromeController(),
            ),
          ],
          child: PrismApp(
            theme: frostedTheme(
              brightness: Brightness.light,
              accentArgb: defaultAccent.toARGB32(),
            ),
            localizationsDelegates: FrostedUiLocalizations.delegates,
            supportedLocales: const [Locale('zh', 'CN')],
            locale: const Locale('zh', 'CN'),
            builder: (context, child) => ViewScope(
              size: const Size(412, 915),
              isMobile: true,
              child: child ?? const SizedBox.shrink(),
            ),
            home: const ForumPage(forumName: '高通'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(loadCount, 1);

      final scrollFinder = find.byType(CustomScrollView);
      final scrollableState = tester.state<ScrollableState>(
        find
            .descendant(of: scrollFinder, matching: find.byType(Scrollable))
            .first,
      );
      scrollableState.position.jumpTo(600);
      await tester.pumpAndSettle();
      expect(scrollableState.position.pixels, greaterThan(400));

      // 右下角悬浮刷新按钮（Semantics label: 刷新）
      await tester.tap(find.bySemanticsLabel('刷新'));
      await tester.pumpAndSettle();
      expect(loadCount, 2);
      expect(scrollableState.position.pixels, equals(0.0));
    });
  });
}
