import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_frosted/core/html_text.dart';
import 'package:tieba_frosted/data/cookie_vault.dart';
import 'package:tieba_frosted/data/local_db.dart';
import 'package:tieba_frosted/data/models.dart';
import 'package:tieba_frosted/data/settings.dart';
import 'package:tieba_frosted/data/store.dart';
import 'package:tieba_frosted/ui/theme.dart';
import 'package:tieba_frosted/ui/widgets/author_remark.dart';
import 'package:tieba_frosted/ui/widgets/post_tile.dart';
import 'package:tieba_frosted/ui/widgets/subpost_tile.dart';
import 'package:tieba_frosted/ui/widgets/thread_card.dart';

const _user = TiebaUser(
  id: 1001,
  name: 'orig_id',
  nameShow: '原始贴吧昵称',
  levelId: 11,
);

const _longUser = TiebaUser(
  id: 1002,
  name: 'very_long_id',
  nameShow: '一个超级超级超级长的原始贴吧昵称',
  levelId: 12,
);

Future<Widget> _host(
  Widget child, {
  required Map<int, String> remarks,
  CommentStyle style = CommentStyle.card,
  bool forumFirst = false,
  Brightness brightness = Brightness.light,
  double width = 360,
}) async {
  SharedPreferences.setMockInitialValues({
    'comment_style': style.index,
    'card_header_forum_first': forumFirst,
  });
  final prefs = await SharedPreferences.getInstance();
  final settings = FrostedSettings(prefs);
  final store = FrostedStore(
    db: LocalDb.inMemory(),
    prefs: prefs,
    cookies: CookieVault(),
  );
  await store.init();
  for (final e in remarks.entries) {
    await store.setRemark(uid: e.key, remark: e.value);
  }
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<FrostedSettings>.value(value: settings),
      ChangeNotifierProvider<FrostedStore>.value(value: store),
    ],
    child: PrismApp(
      theme: frostedTheme(
        brightness: brightness,
        accentArgb: defaultAccent.toARGB32(),
      ),
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 800)),
        child: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: width,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: child,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('Issue #47: 备注不覆盖原昵称，独立徽标区分显示', () {
    testWidgets('PostTile 卡片与融合样式保留原昵称并渲染 AuthorRemarkBadge', (tester) async {
      const post = TiebaPost(
        id: 1,
        floor: 2,
        authorId: 1001,
        author: _user,
        content: [RichTextNode('回复正文')],
        subPostNumber: 1,
        subPosts: [
          TiebaSubPost(
            id: 11,
            authorId: 1001,
            author: _user,
            content: [RichTextNode('楼中楼内容')],
          ),
        ],
      );
      for (final style in CommentStyle.values) {
        await tester.pumpWidget(
          await _host(
            const PostTile(post: post),
            remarks: const {1001: '高中同桌'},
            style: style,
          ),
        );
        await tester.pump();
        expect(find.text('原始贴吧昵称'), findsOneWidget);
        expect(
          find.textContaining('原始贴吧昵称', findRichText: true),
          findsNWidgets(2),
          reason: '$style 主楼层与楼中楼预览都应保留原昵称',
        );
        expect(find.byType(AuthorRemarkBadge), findsNWidgets(2));
        expect(find.text('高中同桌'), findsNWidgets(2));
        expect(find.textContaining('[备注]', findRichText: true), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('SubPostTile 卡片与融合样式保留原昵称并显示备注徽标', (tester) async {
      const sub = TiebaSubPost(
        id: 21,
        authorId: 1001,
        author: _user,
        content: [RichTextNode('二级回复')],
      );
      for (final style in CommentStyle.values) {
        await tester.pumpWidget(
          await _host(
            const SubPostTile(subPost: sub),
            remarks: const {1001: '舍友'},
            style: style,
          ),
        );
        await tester.pump();
        expect(find.text('原始贴吧昵称'), findsOneWidget);
        expect(find.byType(AuthorRemarkBadge), findsOneWidget);
        expect(find.text('舍友'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('ThreadCard 两种头部布局均保留原昵称并显示备注徽标', (tester) async {
      const thread = TiebaThread(
        id: 31,
        threadId: 31,
        title: '备注展示测试帖',
        forumName: '测试',
        author: _user,
      );
      for (final forumFirst in const [false, true]) {
        await tester.pumpWidget(
          await _host(
            const ThreadCard(thread: thread),
            remarks: const {1001: '大佬'},
            forumFirst: forumFirst,
          ),
        );
        await tester.pump();
        expect(
          find.textContaining('原始贴吧昵称', findRichText: true),
          findsOneWidget,
          reason: 'forumFirst=$forumFirst 模式不得覆盖原昵称',
        );
        expect(find.byType(AuthorRemarkBadge), findsOneWidget);
        expect(find.text('大佬'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('窄屏下超长昵称与超长备注并存不溢出', (tester) async {
      const post = TiebaPost(
        id: 41,
        floor: 3,
        authorId: 1002,
        author: _longUser,
        content: [RichTextNode('正文')],
      );
      await tester.pumpWidget(
        await _host(
          PostTile(
            post: post,
            lzUserId: 1002,
            onMoreTap: () {},
          ),
          remarks: const {1002: '一个非常非常长的本地自定义备注名'},
          width: 360,
        ),
      );
      await tester.pump();
      expect(find.text('一个超级超级超级长的原始贴吧昵称'), findsOneWidget);
      expect(find.byType(AuthorRemarkBadge), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
