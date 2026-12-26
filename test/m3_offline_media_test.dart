import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_frosted/core/html_text.dart';
import 'package:tieba_frosted/core/thread_markdown.dart';
import 'package:tieba_frosted/data/local_db.dart';
import 'package:tieba_frosted/data/media_saver.dart';
import 'package:tieba_frosted/data/models.dart';
import 'package:tieba_frosted/data/offline_service.dart';
import 'package:tieba_frosted/data/settings.dart';
import 'package:tieba_frosted/ui/localizations.dart';
import 'package:tieba_frosted/ui/pages/image_viewer_page.dart';
import 'package:tieba_frosted/ui/theme.dart';
import 'package:tieba_frosted/ui/thread_images.dart';

void main() {
  group('M3 离线看帖缓存（内存数据库）', () {
    test('保存、回读与删除离线帖子完整往返', () async {
      final db = LocalDb.inMemory();
      const thread = TiebaThread(
        id: 1001,
        threadId: 1001,
        title: '离线测试帖',
        forumId: 55,
        forumName: 'flutter',
        author: TiebaUser(id: 1, nameShow: '楼主'),
      );
      const first = TiebaPost(
        id: 10,
        floor: 1,
        author: TiebaUser(id: 1, nameShow: '楼主'),
        content: [RichTextNode('主楼正文')],
      );
      const reply = TiebaPost(
        id: 11,
        floor: 2,
        isTopAgreePost: true,
        author: TiebaUser(id: 2, nameShow: '神评'),
        content: [RichTextNode('沙发回复')],
      );

      final saved = await OfflineThreadService.saveThread(
        db: db,
        dio: Dio(),
        thread: thread,
        firstFloor: first,
        posts: const [reply],
        downloadImages: false,
      );
      expect(saved.postCount, 2);

      final loaded = await OfflineThreadService.loadOfflineThread(db, 1001);
      expect(loaded, isNotNull);
      expect(loaded!.thread.title, '离线测试帖');
      expect(loaded.firstFloorPost!.id, 10);
      expect(loaded.posts.single.isTopAgreePost, isTrue);

      await OfflineThreadService.deleteOfflineThread(db, 1001);
      expect(await OfflineThreadService.loadOfflineThread(db, 1001), isNull);
    });
  });

  group('M3 Markdown 导出', () {
    test('支持整帖导出与仅楼主导出', () {
      const thread = TiebaThread(
        id: 42,
        title: '导出的标题',
        forumName: 'dart',
        author: TiebaUser(id: 1, nameShow: 'Alice'),
      );
      const first = TiebaPost(
        id: 1,
        floor: 1,
        author: TiebaUser(id: 1, nameShow: 'Alice'),
        content: [
          RichTextNode('开头 '),
          RichLinkNode(label: '官网', url: 'https://dart.dev'),
          RichImageNode(url: 'https://img.example/1.jpg', originUrl: ''),
        ],
      );
      const posts = [
        TiebaPost(
          id: 2,
          floor: 2,
          author: TiebaUser(id: 2, nameShow: 'Bob'),
          content: [RichTextNode('路人回复')],
        ),
        TiebaPost(
          id: 3,
          floor: 3,
          author: TiebaUser(id: 1, nameShow: 'Alice'),
          content: [RichTextNode('楼主补充')],
        ),
      ];

      final allMd = renderThreadMarkdown(
        thread: thread,
        firstFloor: first,
        posts: posts,
        onlyLz: false,
      );
      expect(allMd, contains('# 导出的标题'));
      expect(allMd, contains('[官网](https://dart.dev)'));
      expect(allMd, contains('![](https://img.example/1.jpg)'));
      expect(allMd, contains('路人回复'));
      expect(allMd, contains('楼主补充'));

      final lzMd = renderThreadMarkdown(
        thread: thread,
        firstFloor: first,
        posts: posts,
        onlyLz: true,
      );
      expect(lzMd, isNot(contains('路人回复')));
      expect(lzMd, contains('楼主补充'));
    });
  });

  group('M3 看图器所属楼层定位胶囊', () {
    testWidgets('显示所属楼层与作者，点击触发 onLocateFloor', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = FrostedSettings(await SharedPreferences.getInstance());
      (int, int)? located;

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: settings),
            Provider<MediaSaver>.value(value: MediaSaver(Dio())),
          ],
          child: PrismApp(
            theme: frostedTheme(
              brightness: Brightness.dark,
              accentArgb: defaultAccent.toARGB32(),
              style: settings.colorStyle,
            ),
            liquidGlass: null,
            localizationsDelegates: FrostedUiLocalizations.delegates,
            supportedLocales: const [Locale('zh', 'CN')],
            locale: const Locale('zh', 'CN'),
            builder: (context, inner) => ViewScope(
              size: const Size(412, 915),
              isMobile: true,
              child: inner ?? const SizedBox.shrink(),
            ),
            home: ImageViewerPage(
              images: const [
                RichImageNode(url: 'https://example.com/1.jpg', originUrl: ''),
              ],
              imageMetas: const [
                ViewerImageMeta(postId: 99, floor: 5, authorName: '摄影师'),
              ],
              onLocateFloor: (pid, floor) => located = (pid, floor),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('5楼 · 摄影师 ↗'), findsOneWidget);
      await tester.tap(find.text('5楼 · 摄影师 ↗'));
      expect(located, (99, 5));
    });
  });
}
