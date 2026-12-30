import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_frosted/data/settings.dart';
import 'package:tieba_frosted/data/updater.dart';
import 'package:tieba_frosted/ui/localizations.dart';
import 'package:tieba_frosted/ui/theme.dart';
import 'package:tieba_frosted/ui/widgets/common.dart';
import 'package:tieba_frosted/ui/widgets/glyphs.dart';
import 'package:tieba_frosted/ui/widgets/tab_transition.dart';

Widget _host(
  FrostedSettings settings,
  Widget child, {
  UiStyle uiStyle = UiStyle.prism,
  bool disableAnimations = false,
  LiquidGlassQuality? liquidGlass,
}) {
  final theme = frostedTheme(
    brightness: Brightness.light,
    accentArgb: 0xFF4E9EF5,
    uiStyle: uiStyle,
  );
  return MultiProvider(
    providers: [ChangeNotifierProvider<FrostedSettings>.value(value: settings)],
    child: MediaQuery(
      data: MediaQueryData(
        size: const Size(412, 915),
        disableAnimations: disableAnimations,
      ),
      child: PrismApp(
        theme: theme,
        uiStyle: uiStyle,
        liquidGlass: liquidGlass,
        localizationsDelegates: FrostedUiLocalizations.delegates,
        supportedLocales: const [Locale('zh', 'CN')],
        locale: const Locale('zh', 'CN'),
        builder: (context, inner) => ViewScope(
          size: const Size(412, 915),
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
    SharedPreferences.setMockInitialValues({});
    FrostedUpdater.resetInstalledVersionForTest();
  });

  test('FrostedUpdater 回退版本与 pubspec.yaml 保持一致', () {
    final yaml = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$',
      multiLine: true,
    ).firstMatch(yaml);
    expect(match, isNotNull);
    expect(FrostedUpdater.fallbackDisplayVersion, match!.group(1));
    expect(FrostedUpdater.fallbackBuildNumber, match.group(2));
    expect(
      FrostedUpdater.versionLabel,
      '${match.group(1)}（build ${match.group(2)}）',
    );
  });

  test('actionGlyphForLabel 按具体语义优先映射图标', () {
    expect(actionGlyphForLabel('归档帖子'), FrostedGlyphs.archive);
    expect(actionGlyphForLabel('导出离线归档'), FrostedGlyphs.archive);
    expect(actionGlyphForLabel('复制链接'), FrostedGlyphs.copyLink);
    expect(actionGlyphForLabel('复制帖子链接'), FrostedGlyphs.copyLink);
    expect(actionGlyphForLabel('发私信给作者'), FrostedGlyphs.sendDm);
    expect(actionGlyphForLabel('查看转发链'), FrostedGlyphs.repostChain);
    expect(actionGlyphForLabel('图片分享'), FrostedGlyphs.image);
    expect(actionGlyphForLabel('生成分享长图'), FrostedGlyphs.longImage);
    expect(actionGlyphForLabel('取消收藏'), FrostedGlyphs.bookmarkOutline);
    expect(actionGlyphForLabel('收藏帖子'), FrostedGlyphs.bookmark);
    expect(actionGlyphForLabel('复制正文'), FrostedGlyphs.copy);
    expect(actionGlyphForLabel('分享帖子'), FrostedGlyphs.share);
    expect(actionGlyphForLabel('删除评论'), FrostedGlyphs.delete);
    expect(actionGlyphForLabel('回复此楼'), FrostedGlyphs.comment);
    expect(actionGlyphForLabel('屏蔽作者'), FrostedGlyphs.block);
    expect(actionGlyphForLabel('举报帖子'), FrostedGlyphs.shield);
    expect(actionGlyphForLabel('离线缓存本帖'), FrostedGlyphs.download);
    expect(actionGlyphForLabel('置顶此吧'), FrostedGlyphs.pin);
    expect(actionGlyphForLabel('修改备注'), FrostedGlyphs.edit);
    expect(actionGlyphForLabel('在浏览器打开'), FrostedGlyphs.openExternal);
    expect(actionGlyphForLabel('刷新'), FrostedGlyphs.refresh);
    expect(actionGlyphForLabel('未知操作'), FrostedGlyphs.more);
  });

  testWidgets('FrostedAppBar 有返回键时使用 44dp 槽位与 4dp 标题间距', (tester) async {
    final settings = FrostedSettings(await SharedPreferences.getInstance());
    await tester.pumpWidget(
      _host(
        settings,
        const FrostedAppBar(
          leading: FrostedBackButton(),
          title: Text('标题'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final bar = tester.widget<AppBar>(find.byType(AppBar));
    expect(bar.leadingWidth, 44);
    expect(bar.titleSpacing, 4);
  });

  testWidgets('TabCrossFadeHost 在 Prism 与 M3 下均启用淡入并保留 TickerMode', (
    tester,
  ) async {
    final settings = FrostedSettings(await SharedPreferences.getInstance());
    for (final style in const [UiStyle.prism, UiStyle.material3]) {
      await tester.pumpWidget(
        _host(
          settings,
          const TabCrossFadeHost(
            index: 0,
            children: [
              Text('页0', key: ValueKey('p0')),
              Text('页1', key: ValueKey('p1')),
            ],
          ),
          uiStyle: style,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(FadeTransition), findsOneWidget);
      final slot0 = tester.widget<TickerMode>(
        find.byKey(const ValueKey("tab-slot-[<'p0'>]"), skipOffstage: false),
      );
      final slot1 = tester.widget<TickerMode>(
        find.byKey(const ValueKey("tab-slot-[<'p1'>]"), skipOffstage: false),
      );
      expect(slot0.enabled, isTrue);
      expect(slot1.enabled, isFalse);

      await tester.pumpWidget(
        _host(
          settings,
          const TabCrossFadeHost(
            index: 1,
            children: [
              Text('页0', key: ValueKey('p0')),
              Text('页1', key: ValueKey('p1')),
            ],
          ),
          uiStyle: style,
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(FadeTransition), findsNothing);
    }
  });

  testWidgets('FrostedGlassFab 开启液态玻璃时渲染玻璃面板，关闭或 M3 时回退 FloatingActionButton', (
    tester,
  ) async {
    final settings = FrostedSettings(await SharedPreferences.getInstance());
    var tapped = 0;
    var longPressed = 0;

    await tester.pumpWidget(
      _host(
        settings,
        Align(
          alignment: Alignment.bottomRight,
          child: FrostedGlassFab(
            tooltip: '发帖',
            onPressed: () => tapped++,
            onLongPress: () => longPressed++,
            icon: const GlyphIcon(FrostedGlyphs.edit),
          ),
        ),
        liquidGlass: LiquidGlassQuality.standard,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(LiquidGlass), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
    final rect = tester.getRect(find.byType(LiquidGlass));
    expect(rect.height, closeTo(FrostedGlassFab.height, 0.5));
    await tester.tap(find.byType(FrostedGlassFab));
    await tester.longPress(find.byType(FrostedGlassFab));
    expect(tapped, 1);
    expect(longPressed, 1);

    await tester.pumpWidget(
      _host(
        settings,
        Align(
          alignment: Alignment.bottomRight,
          child: FrostedGlassFab(
            tooltip: '发帖',
            onPressed: () {},
            icon: const GlyphIcon(FrostedGlyphs.edit),
          ),
        ),
        liquidGlass: null,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsOneWidget);

    await tester.pumpWidget(
      _host(
        settings,
        Align(
          alignment: Alignment.bottomRight,
          child: FrostedGlassFab(
            tooltip: '发帖',
            label: const Text('回复'),
            onPressed: () {},
            icon: const GlyphIcon(FrostedGlyphs.edit),
          ),
        ),
        uiStyle: UiStyle.material3,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsOneWidget);
    expect(find.text('回复'), findsOneWidget);
  });

  testWidgets('showFrostedActionSheet 自动为动作添加 18dp 左侧单线图标并执行回调', (
    tester,
  ) async {
    final settings = FrostedSettings(await SharedPreferences.getInstance());
    var called = false;
    await tester.pumpWidget(
      _host(
        settings,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showFrostedActionSheet(
              context,
              title: '更多操作',
              actions: [
                ('复制链接', () => called = true),
                ('转发链', () {}),
              ],
            ),
            child: const Text('打开'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('复制链接'), findsOneWidget);
    expect(find.text('转发链'), findsOneWidget);
    final icons = tester
        .widgetList<GlyphIcon>(find.byType(GlyphIcon))
        .map((w) => w.glyph)
        .toList();
    expect(icons, containsAll([FrostedGlyphs.copyLink, FrostedGlyphs.repostChain]));

    await tester.tap(find.text('复制链接'));
    await tester.pumpAndSettle();
    expect(called, isTrue);
  });
}
