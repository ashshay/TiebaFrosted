import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_frosted/core/device.dart';
import 'package:tieba_frosted/core/html_text.dart';
import 'package:tieba_frosted/core/proto_wire.dart';
import 'package:tieba_frosted/data/api.dart';
import 'package:tieba_frosted/data/cookie_vault.dart';
import 'package:tieba_frosted/data/font_scale.dart';
import 'package:tieba_frosted/data/local_db.dart';
import 'package:tieba_frosted/data/media_saver.dart';
import 'package:tieba_frosted/data/models.dart';
import 'package:tieba_frosted/data/proto_codec.dart';
import 'package:tieba_frosted/data/repo.dart';
import 'package:tieba_frosted/data/settings.dart';
import 'package:tieba_frosted/data/store.dart';
import 'package:tieba_frosted/ui/localizations.dart';
import 'package:tieba_frosted/ui/theme.dart';
import 'package:tieba_frosted/ui/widgets/post_tile.dart';
import 'package:tieba_frosted/ui/widgets/profile_header.dart';
import 'package:tieba_frosted/ui/widgets/thread_card.dart';

Uint8List _wrapResponse(Uint8List dataBytes) {
  final outer = ProtoWriter();
  outer.writeMessage(2, dataBytes, emitEmpty: true);
  return outer.toBytes();
}

Future<({FrostedSettings settings, FrostedStore store, TiebaRepo repo})>
_makeEnv([Map<String, Object> seed = const {}]) async {
  SharedPreferences.setMockInitialValues(seed);
  final prefs = await SharedPreferences.getInstance();
  final settings = FrostedSettings(prefs);
  final db = LocalDb.inMemory();
  final store = FrostedStore(db: db, prefs: prefs, cookies: CookieVault());
  await store.init();
  final dio = Dio();
  final api = TiebaApi(
    dio: dio,
    device: TiebaDevice(
      uuid: '00000000-0000-4000-8000-000000000001',
      androidId: '0123456789abcdef',
      firstInstallTime: 1700000000000,
      lastUpdateTime: 1700000000000,
      activeTimestamp: 1700000000000,
    ),
    credentialProvider: () => (
      bduss: '',
      stoken: '',
      tbs: '',
      uid: '',
      zid: '',
      webCookie: '',
    ),
  );
  final repo = TiebaRepo(
    api: api,
    store: store,
    settings: settings,
    db: db,
    mediaSaver: MediaSaver(dio),
  );
  return (settings: settings, store: store, repo: repo);
}

void main() {
  group('M1 Protobuf 解码：转发原帖 / 神评 / 帖子类型', () {
    test('decodePbPageResponse 解码 OriginThreadInfo 与 is_top_agree_post', () {
      final origin = ProtoWriter()
        ..writeString(1, '被转发的原帖标题')
        ..writeString(4, 'flutter')
        ..writeString(5, '99887766')
        ..writeInt64(7, 12345)
        ..writeInt32(16, 42);
      final thread = ProtoWriter()
        ..writeInt64(1, 112233)
        ..writeString(3, '转发讨论')
        ..writeInt32(8, 76)
        ..writeMessage(141, origin.toBytes())
        ..writeInt32(143, 1);
      final post = ProtoWriter()
        ..writeInt64(1, 556677)
        ..writeUint32(3, 2)
        ..writeInt32(45, 1);
      final data = ProtoWriter()
        ..writeMessage(8, thread.toBytes())
        ..writeMessage(6, post.toBytes());

      final res = TiebaProtoCodec.decodePbPageResponse(
        _wrapResponse(data.toBytes()),
      );
      expect(res.thread.isShareThread, isTrue);
      expect(res.thread.isLotteryThread, isTrue);
      expect(res.thread.originThread, isNotNull);
      expect(res.thread.originThread!.title, '被转发的原帖标题');
      expect(res.thread.originThread!.forumName, 'flutter');
      expect(res.thread.originThread!.effectiveThreadId, 99887766);
      expect(res.thread.originThread!.replyNum, 42);
      expect(res.posts.single.isTopAgreePost, isTrue);
    });

    test('普通帖即使携带 tag 141 origin_thread_info 也不得误判为转发原帖', () {
      final selfOrigin = ProtoWriter()
        ..writeString(1, '普通帖子标题')
        ..writeString(4, 'flutter')
        ..writeString(5, '112233')
        ..writeInt64(7, 12345);
      final thread = ProtoWriter()
        ..writeInt64(1, 112233)
        ..writeString(3, '普通帖子标题')
        ..writeMessage(141, selfOrigin.toBytes());
      final firstFloor = ProtoWriter()
        ..writeInt64(1, 1001)
        ..writeUint32(3, 1)
        ..writeMessage(42, selfOrigin.toBytes());
      final data = ProtoWriter()
        ..writeMessage(8, thread.toBytes())
        ..writeMessage(38, firstFloor.toBytes());

      final res = TiebaProtoCodec.decodePbPageResponse(
        _wrapResponse(data.toBytes()),
      );
      expect(res.thread.isShareThread, isFalse);
      expect(res.thread.isShare, isFalse);
      expect(res.thread.originThread, isNull);
      expect(res.firstFloorPost, isNotNull);
      expect(res.firstFloorPost!.originThread, isNull);
    });

    test('is_share_thread 乱序、自引用与仅含吧名及已删原帖均正确处理', () {
      // 143=1 在 141 之前出现仍能识别真转发
      final origin = ProtoWriter()
        ..writeString(1, '真原帖')
        ..writeString(5, '778899');
      final shareReordered = ProtoWriter()
        ..writeInt64(1, 100)
        ..writeInt32(143, 1)
        ..writeMessage(141, origin.toBytes());
      final shareRes = TiebaProtoCodec.decodePbPageResponse(
        _wrapResponse((ProtoWriter()..writeMessage(8, shareReordered.toBytes())).toBytes()),
      );
      expect(shareRes.thread.isShareThread, isTrue);
      expect(shareRes.thread.originThread?.title, '真原帖');

      // 自引用（tid == 当前帖）忽略
      final selfRef = ProtoWriter()
        ..writeInt64(1, 778899)
        ..writeInt32(143, 1)
        ..writeMessage(141, origin.toBytes());
      final selfRes = TiebaProtoCodec.decodePbPageResponse(
        _wrapResponse((ProtoWriter()..writeMessage(8, selfRef.toBytes())).toBytes()),
      );
      expect(selfRes.thread.isShareThread, isFalse);
      expect(selfRes.thread.originThread, isNull);

      // 仅含 fname 视为无有效内容
      final onlyFname = ProtoWriter()..writeString(4, 'flutter');
      final emptyRes = TiebaProtoCodec.decodePbPageResponse(
        _wrapResponse(
          (ProtoWriter()
                ..writeMessage(
                  8,
                  (ProtoWriter()
                        ..writeInt64(1, 200)
                        ..writeInt32(143, 1)
                        ..writeMessage(141, onlyFname.toBytes()))
                      .toBytes(),
                ))
              .toBytes(),
        ),
      );
      expect(emptyRes.thread.isShareThread, isFalse);
      expect(emptyRes.thread.originThread, isNull);

      // 已删除原帖无 tid 仍保留，供 UI 展示「原帖已删除或不可见」
      final deletedOrigin = ProtoWriter()..writeInt32(9, 1);
      final deletedRes = TiebaProtoCodec.decodePbPageResponse(
        _wrapResponse(
          (ProtoWriter()
                ..writeMessage(
                  8,
                  (ProtoWriter()
                        ..writeInt64(1, 300)
                        ..writeInt32(143, 1)
                        ..writeMessage(141, deletedOrigin.toBytes()))
                      .toBytes(),
                ))
              .toBytes(),
        ),
      );
      expect(deletedRes.thread.isShareThread, isTrue);
      expect(deletedRes.thread.originThread?.isDeleted, isTrue);
    });
  });

  group('M1 阅读行距与 FontTuning 兼容性', () {
    test('旧 JSON 无 lineHeight 字段时默认 1.0，新字段往返正常', () {
      final legacy = decodeFontTuning('{"body":{"scale":1.1,"weight":"medium"}}');
      expect(legacy[FontCategory.body]!.scale, 1.1);
      expect(legacy[FontCategory.body]!.lineHeight, 1.0);

      final encoded = encodeFontTuning({
        FontCategory.body: const FontTuning(scale: 1.05, lineHeight: 1.3),
      });
      final decoded = decodeFontTuning(encoded);
      expect(decoded[FontCategory.body]!.lineHeight, 1.3);
      expect(decoded[FontCategory.body]!.isNeutral, isFalse);
      expect(FontCategory.author.supportsLineHeight, isFalse);
      expect(stepLineHeight(2.5, 0), maxLineHeightScale);
      expect(stepLineHeight(0.2, 0), minLineHeightScale);
    });

    test('FrostedSettings 持久化行距与图片大小', () async {
      final env = await _makeEnv();
      await env.settings.setLineHeightScale(1.25);
      await env.settings.setFeedImageSize(FeedImageSize.large);
      await env.settings.setMinPostLevel(6);
      await env.settings.setIncognitoMode(true);
      await env.settings.setHideIpAddress(true);

      final reloaded = FrostedSettings(await SharedPreferences.getInstance());
      expect(reloaded.lineHeightScale, 1.25);
      expect(reloaded.feedImageSize, FeedImageSize.large);
      expect(reloaded.minPostLevel, 6);
      expect(reloaded.incognitoMode, isTrue);
      expect(reloaded.hideIpAddress, isTrue);
    });
  });

  group('M1 点赞 / 点踩状态机与净化过滤', () {
    test('TiebaAgree 点赞与点踩互斥切换', () {
      const base = TiebaAgree(agreeNum: 5, disagreeNum: 1, diffAgreeNum: 4);
      final agreed = base.toggleAgree();
      expect(agreed.isAgreed, isTrue);
      expect(agreed.isDisagreed, isFalse);
      expect(agreed.agreeNum, 6);

      final disagreed = agreed.toggleDisagree();
      expect(disagreed.isDisagreed, isTrue);
      expect(disagreed.isAgreed, isFalse);
      expect(disagreed.agreeNum, 5);
      expect(disagreed.disagreeNum, 2);

      final backToNone = disagreed.toggleDisagree();
      expect(backToNone.hasAgree, 0);
      expect(backToNone.disagreeNum, 1);
    });

    test('filterThreads 过滤投票 / 打分 / 抽奖 / 带货推广贴', () async {
      final env = await _makeEnv();
      await env.settings.setBlockPollThread(true);
      await env.settings.setBlockScoreThread(true);
      await env.settings.setBlockLotteryThread(true);
      await env.settings.setBlockGoodsThread(true);

      final list = [
        const TiebaThread(id: 1, title: '普通帖'),
        const TiebaThread(id: 2, title: '投票帖', poll: TiebaPoll()),
        const TiebaThread(id: 3, title: '打分帖', threadTypes: 75),
        const TiebaThread(id: 4, title: '抽奖帖', threadTypes: 76),
        const TiebaThread(
          id: 5,
          title: '好物链接',
          richAbstract: [RichLinkNode(label: '口令', url: 'https://m.tb.cn/abc')],
        ),
      ];
      final filtered = env.repo.filterThreads(list);
      expect(filtered.map((e) => e.id).toList(), [1]);
    });

    test('filterPosts 低等级过滤保留1楼、楼主、白名单与未知等级', () async {
      final env = await _makeEnv();
      await env.settings.setMinPostLevel(5);
      await env.store.blockUser(
        uid: 300,
        displayName: '白名单用户',
        isWhitelist: true,
      );

      final posts = const [
        TiebaPost(id: 1, floor: 1, author: TiebaUser(id: 10, levelId: 1)),
        TiebaPost(id: 2, floor: 2, author: TiebaUser(id: 20, levelId: 2)),
        TiebaPost(id: 3, floor: 3, author: TiebaUser(id: 100, levelId: 1)),
        TiebaPost(id: 4, floor: 4, author: TiebaUser(id: 300, levelId: 2)),
        TiebaPost(id: 5, floor: 5, author: TiebaUser(id: 400, levelId: 0)),
        TiebaPost(id: 6, floor: 6, author: TiebaUser(id: 500, levelId: 5)),
      ];
      final filtered = env.repo.filterPosts(posts, lzUserId: 100);
      expect(filtered.map((e) => e.id).toList(), [1, 3, 4, 5, 6]);
    });
  });

  group('M1 UI：转发卡片、神评标签、已读变灰与 IP 隐藏', () {
    testWidgets('ThreadCard 渲染原帖卡片、已读标题变灰及隐藏 IP 属地', (tester) async {
      final env = await _makeEnv();
      await env.settings.setHideIpAddress(true);
      await env.store.recordThreadHistory(
        threadId: 88,
        title: '已读帖',
        forumName: 'test',
      );
      const thread = TiebaThread(
        id: 88,
        title: '已读帖',
        forumName: 'test',
        author: TiebaUser(id: 1, nameShow: '作者', ipAddress: '广东'),
        isShareThread: true,
        originThread: TiebaOriginThread(
          title: '原帖内容标题',
          forumName: 'dart',
          threadId: '666',
        ),
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: env.settings),
            ChangeNotifierProvider.value(value: env.store),
          ],
          child: PrismApp(
            theme: frostedTheme(
              brightness: Brightness.dark,
              accentArgb: defaultAccent.toARGB32(),
              style: env.settings.colorStyle,
            ),
            liquidGlass: null,
            localizationsDelegates: FrostedUiLocalizations.delegates,
            supportedLocales: const [Locale('zh', 'CN')],
            locale: const Locale('zh', 'CN'),
            home: const PrismScaffold(
              bar: ZeroAppBar(),
              body: SingleChildScrollView(child: ThreadCard(thread: thread)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('转发'), findsOneWidget);
      expect(find.text('原帖'), findsOneWidget);
      expect(find.text('原帖内容标题'), findsOneWidget);
      expect(find.textContaining('广东'), findsNothing);
    });

    testWidgets('ThreadCard 对非转发帖即使残留 originThread 也不渲染原帖框', (tester) async {
      final env = await _makeEnv();
      const thread = TiebaThread(
        id: 89,
        title: '普通帖子',
        forumName: 'test',
        isShareThread: false,
        originThread: TiebaOriginThread(
          title: '残留伪原帖',
          forumName: 'dart',
          threadId: '666',
        ),
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: env.settings),
            ChangeNotifierProvider.value(value: env.store),
          ],
          child: PrismApp(
            theme: frostedTheme(
              brightness: Brightness.dark,
              accentArgb: defaultAccent.toARGB32(),
              style: env.settings.colorStyle,
            ),
            liquidGlass: null,
            localizationsDelegates: FrostedUiLocalizations.delegates,
            supportedLocales: const [Locale('zh', 'CN')],
            locale: const Locale('zh', 'CN'),
            home: const PrismScaffold(
              bar: ZeroAppBar(),
              body: SingleChildScrollView(child: ThreadCard(thread: thread)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('转发'), findsNothing);
      expect(find.text('原帖'), findsNothing);
      expect(find.text('残留伪原帖'), findsNothing);
    });

    testWidgets('PostTile 显示神评标签与点踩按钮', (tester) async {
      final env = await _makeEnv();
      var disagreed = false;
      const post = TiebaPost(
        id: 9,
        floor: 2,
        isTopAgreePost: true,
        author: TiebaUser(id: 2, nameShow: '神评作者', ipAddress: '上海'),
        content: [RichTextNode('太有才了')],
      );
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: env.settings),
            ChangeNotifierProvider.value(value: env.store),
          ],
          child: PrismApp(
            theme: frostedTheme(
              brightness: Brightness.dark,
              accentArgb: defaultAccent.toARGB32(),
              style: env.settings.colorStyle,
            ),
            liquidGlass: null,
            localizationsDelegates: FrostedUiLocalizations.delegates,
            supportedLocales: const [Locale('zh', 'CN')],
            locale: const Locale('zh', 'CN'),
            home: PrismScaffold(
              bar: const ZeroAppBar(),
              body: SingleChildScrollView(
                child: PostTile(
                  post: post,
                  onAgreeTap: () {},
                  onDisagreeTap: () => disagreed = true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('神评'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('踩'));
      expect(disagreed, isTrue);
    });
  });
}
