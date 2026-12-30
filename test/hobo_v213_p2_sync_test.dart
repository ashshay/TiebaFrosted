import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_frosted/core/device.dart';
import 'package:tieba_frosted/core/html_text.dart';
import 'package:tieba_frosted/data/api.dart';
import 'package:tieba_frosted/data/backup_service.dart';
import 'package:tieba_frosted/data/cookie_vault.dart';
import 'package:tieba_frosted/data/local_db.dart';
import 'package:tieba_frosted/data/media_saver.dart';
import 'package:tieba_frosted/data/models.dart';
import 'package:tieba_frosted/data/notice_center.dart';
import 'package:tieba_frosted/data/repo.dart';
import 'package:tieba_frosted/data/settings.dart';
import 'package:tieba_frosted/data/store.dart';
import 'package:tieba_frosted/data/updater.dart';
import 'package:tieba_frosted/app.dart';
import 'package:tieba_frosted/ui/localizations.dart';
import 'package:tieba_frosted/ui/pages/forum_page.dart';
import 'package:tieba_frosted/ui/pages/home_page.dart';
import 'package:tieba_frosted/ui/pages/settings_font_page.dart';
import 'package:tieba_frosted/ui/pages/share_card_page.dart';
import 'package:tieba_frosted/ui/settings_index.dart';
import 'package:tieba_frosted/ui/theme.dart';
import 'package:tieba_frosted/ui/widgets/common.dart';
import 'package:tieba_frosted/ui/widgets/emoji_panel.dart';
import 'package:tieba_frosted/ui/widgets/frosted_half_sheet.dart';
import 'package:tieba_frosted/ui/widgets/qr_code_view.dart';

class _EmptyAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromBytes(const [0x12, 0x00], 200);

  @override
  void close({bool force = false}) {}
}

class _KeyboardProbe extends StatefulWidget {
  const _KeyboardProbe({required this.onMeasured});

  final void Function(double captured, double panelHeight) onMeasured;

  @override
  State<_KeyboardProbe> createState() => _KeyboardProbeState();
}

class _KeyboardProbeState extends State<_KeyboardProbe>
    with KeyboardHeightCapture<_KeyboardProbe> {
  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    widget.onMeasured(capturedKeyboardHeight, emojiPanelHeight(220, bottom));
    return const SizedBox.shrink();
  }
}

Widget _wrapApp(
  FrostedSettings settings,
  Widget child, {
  LiquidGlassQuality? liquidGlass = LiquidGlassQuality.standard,
  Size size = const Size(412, 915),
  EdgeInsets padding = EdgeInsets.zero,
  EdgeInsets viewInsets = EdgeInsets.zero,
}) {
  return MultiProvider(
    providers: [ChangeNotifierProvider<FrostedSettings>.value(value: settings)],
    child: MediaQuery(
      data: MediaQueryData(
        size: size,
        padding: padding,
        viewPadding: padding,
        viewInsets: viewInsets,
      ),
      child: PrismApp(
        theme: frostedTheme(brightness: Brightness.light, accentArgb: 0xFF4E9EF5),
        liquidGlass: liquidGlass,
        localizationsDelegates: FrostedUiLocalizations.delegates,
        supportedLocales: const [Locale('zh', 'CN')],
        locale: const Locale('zh', 'CN'),
        builder: (context, inner) => ViewScope(
          size: size,
          isMobile: true,
          child: inner ?? const SizedBox.shrink(),
        ),
        home: child,
      ),
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'v2_welcome_shown': true,
      'community_group_prompt_seen': true,
      'auto_check_updates': false,
      'notify_interval': 0,
    });
  });

  test('status_side_padding 钳制、持久化、备份白名单与搜索直达', () async {
    final prefs = await SharedPreferences.getInstance();
    final settings = FrostedSettings(prefs);
    expect(settings.statusSidePadding, FrostedSettings.defaultStatusSidePadding);

    await settings.setStatusSidePadding(99);
    expect(settings.statusSidePadding, FrostedSettings.maxStatusSidePadding);
    await settings.setStatusSidePadding(-5);
    expect(settings.statusSidePadding, FrostedSettings.minStatusSidePadding);
    await settings.setStatusSidePadding(24.4);
    expect(settings.statusSidePadding, 24);

    final reloaded = FrostedSettings(await SharedPreferences.getInstance());
    expect(reloaded.statusSidePadding, 24);
    expect(BackupService.safeSettingKeys, contains('status_side_padding'));
    expect(
      searchSettingsIndex('正文左右边距').map((e) => e.title),
      contains('正文左右边距'),
    );
  });

  test('formatShareCardTime 输出 YYYY-MM-DD HH:mm 绝对时间', () {
    final dt = DateTime(2026, 1, 5, 8, 7);
    final sec = dt.millisecondsSinceEpoch ~/ 1000;
    expect(formatShareCardTime(sec), '2026-01-05 08:07');
    expect(formatShareCardTime(0), '');
  });

  testWidgets('KeyboardHeightCapture 从 HalfSheetKeyboard 捕获最大键盘高度并计算等高面板', (
    tester,
  ) async {
    final settings = FrostedSettings(await SharedPreferences.getInstance());
    double captured = 0;
    double panel = 0;

    await tester.pumpWidget(
      _wrapApp(
        settings,
        HalfSheetKeyboard(
          height: 312,
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(412, 915),
              padding: EdgeInsets.only(bottom: 24),
              viewInsets: EdgeInsets.zero,
            ),
            child: _KeyboardProbe(
              onMeasured: (c, p) {
                captured = c;
                panel = p;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(captured, 312);
    expect(panel, 288);

    // 动画回落后的较小值不应覆盖已记录的最大高度。
    await tester.pumpWidget(
      _wrapApp(
        settings,
        HalfSheetKeyboard(
          height: 120,
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(412, 915),
              padding: EdgeInsets.only(bottom: 24),
              viewInsets: EdgeInsets.zero,
            ),
            child: _KeyboardProbe(
              onMeasured: (c, p) {
                captured = c;
                panel = p;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(captured, 312);
    expect(panel, 288);
  });

  test('NoticeCenter.markKindSeen 仅清除指定类别未读', () async {
    final prefs = await SharedPreferences.getInstance();
    final settings = FrostedSettings(prefs);
    final db = LocalDb.inMemory();
    final store = FrostedStore(db: db, prefs: prefs, cookies: CookieVault());
    await db.upsertAccount(
      const AccountRecord(
        uid: '2001',
        name: 'u',
        nameShow: '测试号',
        bduss: 'B',
        stoken: 'S',
      ),
    );
    await store.init();
    final api = TiebaApi(
      device: TiebaDevice.ephemeral(),
      dio: Dio()..httpClientAdapter = _EmptyAdapter(),
      credentialProvider: () =>
          (bduss: 'B', stoken: 'S', tbs: '', uid: '2001', zid: '', webCookie: ''),
    );
    final repo = TiebaRepo(
      api: api,
      store: store,
      settings: settings,
      db: db,
      mediaSaver: MediaSaver(api.rawDio),
    );
    store.saveNoticeState(
      '2001',
      items: [
        const NoticeItem(
          id: 'reply:1',
          kind: NoticeKind.reply,
          item: NotificationItem(
            threadId: 1,
            postId: 1,
            title: '帖1',
            content: '回复内容',
            userName: '甲',
            time: 10,
          ),
        ).toJson(),
        const NoticeItem(
          id: 'like:2:9',
          kind: NoticeKind.like,
          item: NotificationItem(
            threadId: 2,
            postId: 2,
            title: '帖2',
            content: '',
            userId: 9,
            userName: '乙',
            time: 11,
          ),
        ).toJson(),
      ],
      seen: const [],
    );
    final center = NoticeCenter(repo: repo, store: store, settings: settings);
    expect(center.unreadCount, 2);
    expect(center.unreadOf(NoticeKind.reply), 1);
    expect(center.unreadOf(NoticeKind.like), 1);

    expect(center.markKindSeen(NoticeKind.reply), isTrue);
    expect(center.unreadOf(NoticeKind.reply), 0);
    expect(center.unreadOf(NoticeKind.like), 1);
    expect(center.unreadCount, 1);
    expect(center.markKindSeen(NoticeKind.reply), isFalse);
    center.dispose();
  });

  testWidgets('SettingsFontPage 支持调整正文左右边距', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final settings = FrostedSettings(await SharedPreferences.getInstance());
    await tester.pumpWidget(_wrapApp(settings, const SettingsFontPage()));
    await tester.pumpAndSettle();

    final slider = find.byKey(const ValueKey('status-side-padding-slider'));
    await tester.scrollUntilVisible(slider, 200);
    await tester.pumpAndSettle();
    await tester.drag(slider, const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(settings.statusSidePadding, greaterThan(16));
  });

  testWidgets('Prism 首页显示液态玻璃签到 FAB 且顶栏不重复放置；吧页刷新钮叠在发帖 FAB 上方', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final prefs = await SharedPreferences.getInstance();
    final settings = FrostedSettings(prefs);
    final db = LocalDb.inMemory();
    await db.upsertAccount(
      const AccountRecord(
        uid: '3001',
        name: 'u',
        nameShow: '测试号',
        bduss: 'B',
        stoken: 'S',
      ),
    );
    final store = FrostedStore(db: db, prefs: prefs, cookies: CookieVault());
    await store.init();
    final api = TiebaApi(
      device: TiebaDevice.ephemeral(),
      dio: Dio()..httpClientAdapter = _EmptyAdapter(),
      credentialProvider: () =>
          (bduss: 'B', stoken: 'S', tbs: '', uid: '3001', zid: '', webCookie: ''),
    );
    final mediaSaver = MediaSaver(api.rawDio);
    final repo = TiebaRepo(
      api: api,
      store: store,
      settings: settings,
      db: db,
      mediaSaver: mediaSaver,
    );

    await tester.pumpWidget(
      TiebaFrostedApp(
        settings: settings,
        store: store,
        db: db,
        mediaSaver: mediaSaver,
        repo: repo,
        updater: FrostedUpdater(prefs),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(HomePage), findsOneWidget);
    expect(find.byType(FrostedGlassFab), findsOneWidget);
    // HomePage 顶栏内不再有重复的「一键签到」IconButton。
    expect(
      find.descendant(
        of: find.byType(HomePage),
        matching: find.bySemanticsLabel('一键签到'),
      ),
      findsNothing,
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<FrostedSettings>.value(value: settings),
          ChangeNotifierProvider<FrostedStore>.value(value: store),
          Provider<TiebaRepo>.value(value: repo),
          Provider<LocalDb>.value(value: db),
          Provider<MediaSaver>.value(value: mediaSaver),
        ],
        child: PrismApp(
          theme: frostedTheme(brightness: Brightness.light, accentArgb: 0xFF4E9EF5),
          liquidGlass: LiquidGlassQuality.standard,
          localizationsDelegates: FrostedUiLocalizations.delegates,
          supportedLocales: const [Locale('zh', 'CN')],
          locale: const Locale('zh', 'CN'),
          builder: (context, inner) => ViewScope(
            size: const Size(412, 915),
            isMobile: true,
            child: inner ?? const SizedBox.shrink(),
          ),
          home: const ForumPage(forumName: '测试'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final fabRect = tester.getRect(find.byType(FrostedGlassFab));
    final refreshFinder = find.bySemanticsLabel('刷新');
    expect(refreshFinder, findsOneWidget);
    expect(tester.getRect(refreshFinder).bottom, lessThan(fabRect.top));
  });

  testWidgets('ShareCardPage 评论长图包含原帖引用、绝对时间、显式九宫格与原帖二维码', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final settings = FrostedSettings(await SharedPreferences.getInstance());
    final dt = DateTime(2026, 6, 15, 9, 5);
    final sec = dt.millisecondsSinceEpoch ~/ 1000;
    const thread = TiebaThread(
      id: 123456,
      forumName: 'Flutter',
      title: '这是一个原帖标题',
      author: TiebaUser(id: 1, nameShow: '楼主'),
    );
    final originPost = TiebaPost(
      id: 1,
      floor: 1,
      time: sec,
      author: const TiebaUser(id: 1, nameShow: '楼主'),
      content: const [RichTextNode('原帖正文内容')],
    );
    final commentPost = TiebaPost(
      id: 2,
      floor: 5,
      time: sec,
      author: const TiebaUser(id: 2, nameShow: '评论用户'),
      content: [
        const RichTextNode('一条带五张图的评论'),
        for (var i = 0; i < 5; i++)
          RichImageNode(
            url: 'https://example.com/$i.jpg',
            originUrl: 'https://example.com/$i.jpg',
          ),
      ],
    );

    await tester.pumpWidget(
      _wrapApp(
        settings,
        ShareCardPage(
          thread: thread,
          post: commentPost,
          originPost: originPost,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('share-card-origin-quote')), findsOneWidget);
    expect(find.byKey(const ValueKey('share-card-time')), findsOneWidget);
    expect(find.text('2026-06-15 09:05'), findsAtLeastNWidgets(1));
    expect(find.byType(GridView), findsNothing);
    expect(find.byKey(const ValueKey('share-card-grid')), findsOneWidget);
    final qr = tester.widget<QrCodeView>(find.byKey(const ValueKey('share-card-qr')));
    expect(qr.data, 'https://tieba.baidu.com/p/123456');

    final row = tester.widget<Row>(find.byKey(const ValueKey('share-card-toggle-row')));
    expect(row.children.whereType<Expanded>().length, 3);
    expect(find.textContaining('[图片]'), findsNothing);

    // 2 图主楼：正文不残留 [图片]，且使用 2 列对称布局（无空占位格）。
    final twoImgPost = TiebaPost(
      id: 3,
      floor: 1,
      time: sec,
      author: const TiebaUser(id: 1, nameShow: '楼主'),
      content: const [
        RichTextNode('两张图正文'),
        RichImageNode(
          url: 'https://example.com/a.jpg',
          originUrl: 'https://example.com/a.jpg',
        ),
        RichImageNode(
          url: 'https://example.com/b.jpg',
          originUrl: 'https://example.com/b.jpg',
        ),
      ],
    );
    await tester.pumpWidget(
      _wrapApp(settings, ShareCardPage(thread: thread, post: twoImgPost)),
    );
    await tester.pumpAndSettle();
    expect(find.text('两张图正文'), findsOneWidget);
    expect(find.textContaining('[图片]'), findsNothing);
    final gridCol = tester.widget<Column>(
      find.byKey(const ValueKey('share-card-grid')),
    );
    expect(gridCol.children.whereType<Row>(), hasLength(1));
    final imgRow = gridCol.children.whereType<Row>().single;
    expect(imgRow.children.whereType<Expanded>(), hasLength(2));
  });
}
