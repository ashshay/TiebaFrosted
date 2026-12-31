import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_frosted/core/device.dart';
import 'package:tieba_frosted/core/proto_wire.dart';
import 'package:tieba_frosted/data/api.dart';
import 'package:tieba_frosted/data/cookie_vault.dart';
import 'package:tieba_frosted/data/local_db.dart';
import 'package:tieba_frosted/data/media_saver.dart';
import 'package:tieba_frosted/data/models.dart';
import 'package:tieba_frosted/data/proto_codec.dart';
import 'package:tieba_frosted/data/repo.dart';
import 'package:tieba_frosted/data/settings.dart';
import 'package:tieba_frosted/data/store.dart';
import 'package:tieba_frosted/ui/localizations.dart';
import 'package:tieba_frosted/ui/theme.dart';

TiebaThread _t(int id) =>
    TiebaThread(id: id, threadId: id, title: 'T$id', forumName: '显卡');

class _BatchApi extends TiebaApi {
  _BatchApi()
    : super(
        device: TiebaDevice.ephemeral(),
        credentialProvider: () =>
            (bduss: '', stoken: '', tbs: '', uid: '', zid: '', webCookie: ''),
      );

  final List<({int loadType, int page})> personalizedCalls = [];
  final List<({String pageTag, int lastUnix, int loadType})> concernCalls = [];

  Future<PersonalizedPageResult> Function(int loadType, int page)?
  onPersonalized;
  Future<ConcernPageResult> Function(
    String pageTag,
    int lastRequestUnix,
    int loadType,
  )?
  onConcern;

  @override
  Future<PersonalizedPageResult> personalized({
    int loadType = 1,
    int page = 1,
  }) {
    personalizedCalls.add((loadType: loadType, page: page));
    return onPersonalized!(loadType, page);
  }

  @override
  Future<ConcernPageResult> userLikeFeed({
    String pageTag = '',
    int lastRequestUnix = 0,
    int loadType = 1,
  }) {
    concernCalls.add((
      pageTag: pageTag,
      lastUnix: lastRequestUnix,
      loadType: loadType,
    ));
    return onConcern!(pageTag, lastRequestUnix, loadType);
  }
}

Future<({TiebaRepo repo, _BatchApi api})> _makeRepo() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final settings = FrostedSettings(prefs);
  final db = LocalDb.inMemory();
  final store = FrostedStore(db: db, prefs: prefs, cookies: CookieVault());
  await store.init();
  final api = _BatchApi();
  final repo = TiebaRepo(
    api: api,
    store: store,
    settings: settings,
    db: db,
    mediaSaver: MediaSaver(Dio()),
  );
  return (repo: repo, api: api);
}

void main() {
  test('encodePersonalizedRequest 请求 page_thread_count = 30', () {
    final bytes = TiebaProtoCodec.encodePersonalizedRequest(
      device: TiebaDevice.ephemeral(),
      loadType: 1,
      page: 1,
    );
    var pageThreadCount = 0;
    ProtoReader(bytes).forEachField((tag, wire, r) {
      if (tag == 1 && wire == WireType.lengthDelimited) {
        r.readSubReader().forEachField((ct, cw, cr) {
          if (ct == 5 && cw == WireType.varint) {
            pageThreadCount = cr.readUint32();
            return true;
          }
          return false;
        });
        return true;
      }
      return false;
    });
    expect(pageThreadCount, 30);
  });

  group('TiebaRepo 动态页刷新扩量', () {
    test('推荐流刷新并发拉取 3 批并按 effectiveId 去重', () async {
      final env = await _makeRepo();
      env.api.onPersonalized = (loadType, page) async => PersonalizedPageResult(
        threads: switch (page) {
          1 => [_t(1), _t(2)],
          2 => [_t(2), _t(3), _t(4)],
          _ => [_t(4), _t(5)],
        },
      );

      final list = await env.repo.getPersonalized(loadType: 1, page: 1);

      expect(env.api.personalizedCalls, [
        (loadType: 1, page: 1),
        (loadType: 1, page: 2),
        (loadType: 1, page: 3),
      ]);
      expect(list.map((e) => e.effectiveId), [1, 2, 3, 4, 5]);
    });

    test('推荐流刷新部分批次失败时仍返回其余成功数据，全败才抛出', () async {
      final env = await _makeRepo();
      env.api.onPersonalized = (loadType, page) async {
        if (page == 2) throw StateError('boom');
        return PersonalizedPageResult(threads: [_t(page)]);
      };

      final partial = await env.repo.getPersonalized(loadType: 1, page: 1);
      expect(partial.map((e) => e.effectiveId), [1, 3]);

      env.api.onPersonalized = (_, _) async => throw StateError('all fail');
      expect(
        () => env.repo.getPersonalized(loadType: 1, page: 1),
        throwsStateError,
      );
    });

    test('推荐流加载更多仅发 1 次请求', () async {
      final env = await _makeRepo();
      env.api.onPersonalized = (_, page) async =>
          PersonalizedPageResult(threads: [_t(page)]);

      final list = await env.repo.getPersonalized(loadType: 2, page: 4);
      expect(env.api.personalizedCalls, [(loadType: 2, page: 4)]);
      expect(list.map((e) => e.effectiveId), [4]);
    });

    test('关注流刷新顺序连拉 2 页并保留第 2 页游标，第 2 页失败时保留第 1 页', () async {
      final env = await _makeRepo();
      env.api.onConcern = (pageTag, lastUnix, loadType) async {
        if (pageTag.isEmpty) {
          return ConcernPageResult(
            threads: [_t(10), _t(11)],
            pageTag: 'tag2',
            hasMore: true,
            requestUnix: 100,
          );
        }
        return ConcernPageResult(
          threads: [_t(11), _t(12)],
          pageTag: 'tag3',
          hasMore: true,
          requestUnix: 200,
        );
      };

      final merged = await env.repo.getConcernFeed(loadType: 1);
      expect(env.api.concernCalls, [
        (pageTag: '', lastUnix: 0, loadType: 1),
        (pageTag: 'tag2', lastUnix: 100, loadType: 2),
      ]);
      expect(merged.threads.map((e) => e.effectiveId), [10, 11, 12]);
      expect(merged.pageTag, 'tag3');
      expect(merged.requestUnix, 200);
      expect(merged.hasMore, isTrue);

      env.api.concernCalls.clear();
      env.api.onConcern = (pageTag, lastUnix, loadType) async {
        if (pageTag.isEmpty) {
          return ConcernPageResult(
            threads: [_t(20)],
            pageTag: 'tag-first',
            hasMore: true,
            requestUnix: 300,
          );
        }
        throw StateError('second page fail');
      };

      final fallback = await env.repo.getConcernFeed(loadType: 1);
      expect(fallback.threads.map((e) => e.effectiveId), [20]);
      expect(fallback.pageTag, 'tag-first');
      expect(fallback.requestUnix, 300);
      expect(fallback.hasMore, isTrue);
    });

    test('关注流加载更多仅发 1 次请求', () async {
      final env = await _makeRepo();
      env.api.onConcern = (pageTag, lastUnix, loadType) async =>
          ConcernPageResult(
            threads: [_t(99)],
            pageTag: 'tag-next',
            hasMore: false,
            requestUnix: 400,
          );

      final more = await env.repo.getConcernFeed(
        pageTag: 'tag-old',
        lastRequestUnix: 100,
        loadType: 2,
      );
      expect(env.api.concernCalls, [
        (pageTag: 'tag-old', lastUnix: 100, loadType: 2),
      ]);
      expect(more.threads.map((e) => e.effectiveId), [99]);
    });
  });

  group('PlatformView 路由避让', () {
    testWidgets('CardPageRoute 开启 avoidPlatformViewEffects 时禁用快照', (
      tester,
    ) async {
      await tester.pumpWidget(
        PrismApp(
          theme: frostedTheme(
            brightness: Brightness.light,
            accentArgb: defaultAccent.toARGB32(),
          ),
          localizationsDelegates: FrostedUiLocalizations.delegates,
          supportedLocales: const [Locale('zh', 'CN')],
          locale: const Locale('zh', 'CN'),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                Navigator.of(context).push(
                  CardPageRoute<void>(
                    avoidPlatformViewEffects: true,
                    builder: (_) => const Text('WEBVIEW'),
                  ),
                );
              },
              child: const Text('OPEN'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('OPEN'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      final snapshot = tester.widget<SnapshotWidget>(
        find.byType(SnapshotWidget).last,
      );
      expect(snapshot.controller.allowSnapshotting, isFalse);
      expect(find.text('WEBVIEW'), findsOneWidget);

      await tester.pumpAndSettle();
    });

    testWidgets(
      'SharedAxisPageRoute 开启 avoidPlatformViewEffects 时推入期间保持不透明且无圆角裁剪',
      (tester) async {
        await tester.pumpWidget(
          PrismApp(
            theme: frostedTheme(
              brightness: Brightness.light,
              accentArgb: defaultAccent.toARGB32(),
              uiStyle: UiStyle.material3,
              backdrop: true,
            ),
            uiStyle: UiStyle.material3,
            hasBackdrop: true,
            localizationsDelegates: FrostedUiLocalizations.delegates,
            supportedLocales: const [Locale('zh', 'CN')],
            locale: const Locale('zh', 'CN'),
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  Navigator.of(context).push(
                    SharedAxisPageRoute<void>(
                      avoidPlatformViewEffects: true,
                      builder: (_) => const Text('WEBVIEW_M3'),
                    ),
                  );
                },
                child: const Text('OPEN_M3'),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('OPEN_M3'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 60));

        final opacity = tester.widget<Opacity>(
          find.ancestor(
            of: find.text('WEBVIEW_M3'),
            matching: find.byType(Opacity),
          ).first,
        );
        final clip = tester.widget<ClipRRect>(
          find.ancestor(
            of: find.text('WEBVIEW_M3'),
            matching: find.byType(ClipRRect),
          ).first,
        );
        expect(opacity.opacity, 1.0);
        expect(clip.clipBehavior, Clip.none);

        await tester.pumpAndSettle();
      },
    );
  });
}
