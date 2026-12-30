import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_frosted/core/device.dart';
import 'package:tieba_frosted/core/html_text.dart';
import 'package:tieba_frosted/core/thread_markdown.dart';
import 'package:tieba_frosted/data/api.dart';
import 'package:tieba_frosted/data/cookie_vault.dart';
import 'package:tieba_frosted/data/local_db.dart';
import 'package:tieba_frosted/data/media_saver.dart';
import 'package:tieba_frosted/data/models.dart';
import 'package:tieba_frosted/data/repo.dart';
import 'package:tieba_frosted/data/settings.dart';
import 'package:tieba_frosted/data/store.dart';
import 'package:tieba_frosted/ui/pages/thread_page.dart';
import 'package:tieba_frosted/ui/theme.dart';
import 'package:tieba_frosted/ui/widgets/common.dart';
import 'package:tieba_frosted/ui/widgets/thread_card.dart';

class _FakeIssue44Repo extends TiebaRepo {
  _FakeIssue44Repo({
    required super.api,
    required super.store,
    required super.settings,
    required super.db,
    required super.mediaSaver,
    required this.result,
  });

  final ThreadPageResult result;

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
  }) async => result;
}

Future<Widget> _wrapThreadPage({
  required ThreadPageResult result,
  CommentStyle commentStyle = CommentStyle.card,
}) async {
  SharedPreferences.setMockInitialValues({
    'comment_style': commentStyle.index,
  });
  final prefs = await SharedPreferences.getInstance();
  final settings = FrostedSettings(prefs);
  final db = LocalDb.inMemory();
  final store = FrostedStore(db: db, prefs: prefs, cookies: CookieVault());
  await store.init();
  final api = TiebaApi(
    device: TiebaDevice.ephemeral(),
    credentialProvider: () =>
        (bduss: '', stoken: '', tbs: '', uid: '', zid: '', webCookie: ''),
  );
  final repo = _FakeIssue44Repo(
    api: api,
    store: store,
    settings: settings,
    db: db,
    mediaSaver: MediaSaver(Dio()),
    result: result,
  );
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<FrostedSettings>.value(value: settings),
      ChangeNotifierProvider<FrostedStore>.value(value: store),
      Provider<TiebaRepo>.value(value: repo),
    ],
    child: PrismApp(
      theme: frostedTheme(
        brightness: Brightness.light,
        accentArgb: defaultAccent.toARGB32(),
      ),
      builder: (context, child) => ViewScope(
        size: const Size(400, 900),
        isMobile: true,
        child: child ?? const SizedBox.shrink(),
      ),
      home: ThreadPage(
        threadId: result.thread.effectiveId,
        forumName: result.forum.name,
      ),
    ),
  );
}

const _lz = TiebaUser(id: 1, name: 'lz', nameShow: '楼主');
const _firstFloor = TiebaPost(
  id: 101,
  floor: 1,
  time: 1764000000,
  authorId: 1,
  author: _lz,
  content: [RichTextNode('主楼镇楼内容')],
);
const _replyFloor = TiebaPost(
  id: 102,
  floor: 2,
  time: 1764000060,
  authorId: 2,
  author: TiebaUser(id: 2, name: 'u2', nameShow: '沙发'),
  content: [RichTextNode('二楼回复内容')],
);

void main() {
  group('Issue #37: iOS frosted/media 接线', () {
    test('TiebaMediaSaver.swift 已注册进 AppDelegate 与 Xcode 工程', () {
      final saver = File('ios/Runner/TiebaMediaSaver.swift').readAsStringSync();
      expect(saver, contains('name: "frosted/media"'));
      expect(saver, contains('case "saveImage":'));
      expect(saver, contains('case "saveVideo":'));
      expect(saver, contains('status == .authorized || status == .limited'));
      expect(saver, contains('addResource(with: .photo, data: data'));

      final delegate = File('ios/Runner/AppDelegate.swift').readAsStringSync();
      expect(delegate, contains('TiebaWebSession().register(with: messenger)'));
      expect(delegate, contains('TiebaNativeHttp().register(with: messenger)'));
      expect(delegate, contains('TiebaScreenAwake().register(with: messenger)'));
      expect(delegate, contains('TiebaMediaSaver().register(with: messenger)'));

      final pbx = File(
        'ios/Runner.xcodeproj/project.pbxproj',
      ).readAsStringSync();
      expect(pbx, contains('TiebaMediaSaver.swift in Sources'));
      expect(pbx, contains('TiebaMediaSaver.swift */ = {isa = PBXFileReference'));
      expect(
        'TiebaMediaSaver.swift'.allMatches(pbx).length,
        greaterThanOrEqualTo(4),
      );

      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(plist, contains('NSPhotoLibraryAddUsageDescription'));
    });
  });

  group('Issue #44: 回复数口径与卡片模式主楼区分', () {
    test('displayReplyNum 扣除 1 楼且不小于 0，原始 replyNum 保持不变', () {
      expect(const TiebaThread(id: 1, replyNum: 0).displayReplyNum, 0);
      expect(const TiebaThread(id: 1, replyNum: 1).displayReplyNum, 0);
      expect(const TiebaThread(id: 1, replyNum: 2).displayReplyNum, 1);
      expect(const TiebaThread(id: 1, replyNum: 10).displayReplyNum, 9);
      expect(const TiebaThread(id: 1, replyNum: 1).replyNum, 1);

      expect(const TiebaOriginThread(replyNum: 0).displayReplyNum, 0);
      expect(const TiebaOriginThread(replyNum: 1).displayReplyNum, 0);
      expect(const TiebaOriginThread(replyNum: 6).displayReplyNum, 5);
    });

    test('Markdown 导出使用扣除主楼后的回复数', () {
      final noReply = renderThreadMarkdown(
        thread: const TiebaThread(id: 1, title: '新帖', replyNum: 1),
        posts: const [],
      );
      expect(noReply, isNot(contains('**回复**')));

      final withReplies = renderThreadMarkdown(
        thread: const TiebaThread(id: 1, title: '热帖', replyNum: 6),
        posts: const [],
      );
      expect(withReplies, contains('- **回复**：5'));
    });

    testWidgets('ThreadCard 无回复（replyNum=1）显示「回复」而非「1」', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = FrostedSettings(await SharedPreferences.getInstance());
      await tester.pumpWidget(
        ChangeNotifierProvider<FrostedSettings>.value(
          value: settings,
          child: PrismApp(
            theme: frostedTheme(
              brightness: Brightness.light,
              accentArgb: defaultAccent.toARGB32(),
            ),
            home: const ThreadCard(
              thread: TiebaThread(
                id: 10,
                threadId: 10,
                title: '刚发的零回复帖',
                forumName: '测试',
                replyNum: 1,
                author: _lz,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('回复'), findsOneWidget);
      expect(find.text('1'), findsNothing);
    });

    testWidgets('ThreadPage 无回复时主楼不显示「1」，也不显示「全部回复」栏', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        await _wrapThreadPage(
          result: const ThreadPageResult(
            thread: TiebaThread(
              id: 700,
              threadId: 700,
              title: '零回复测试帖',
              forumId: 1,
              forumName: '测试',
              author: _lz,
              replyNum: 1,
            ),
            forum: TiebaForum(id: 1, name: '测试'),
            page: TiebaPageInfo(currentPage: 1, totalPage: 1, hasMore: false),
            firstFloorPost: _firstFloor,
            posts: [_firstFloor],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('还没有回复'), findsOneWidget);
      expect(find.text('全部回复'), findsNothing);
      final firstCard = find.byKey(const ValueKey('post-1-101'));
      expect(
        find.descendant(of: firstCard, matching: find.text('回复')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: firstCard, matching: find.text('1')),
        findsNothing,
      );
    });

    testWidgets('卡片模式下主楼（1楼）与回复楼（2楼）视觉样式区分并展示「全部回复」分隔栏', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        await _wrapThreadPage(
          result: const ThreadPageResult(
            thread: TiebaThread(
              id: 701,
              threadId: 701,
              title: '卡片区分测试帖',
              forumId: 1,
              forumName: '测试',
              author: _lz,
              replyNum: 2,
            ),
            forum: TiebaForum(id: 1, name: '测试'),
            page: TiebaPageInfo(currentPage: 1, totalPage: 1, hasMore: false),
            firstFloorPost: _firstFloor,
            posts: [_firstFloor, _replyFloor],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('全部回复 · 1'), findsOneWidget);
      final firstCard = tester.widget<FrostedCard>(
        find.descendant(
          of: find.byKey(const ValueKey('post-1-101')),
          matching: find.byType(FrostedCard),
        ),
      );
      final replyCard = tester.widget<FrostedCard>(
        find.descendant(
          of: find.byKey(const ValueKey('post-102')),
          matching: find.byType(FrostedCard),
        ),
      );
      expect(firstCard.fill, isNotNull);
      expect(firstCard.side, isNotNull);
      expect(replyCard.fill, isNull);
      expect(replyCard.side, isNull);
      // 主楼按钮上的回复数也应显示为 1（而非原始 replyNum=2）
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('post-1-101')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );
    });
  });
}
