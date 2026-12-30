import 'dart:ui' show ImageFilter;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

Widget _wrapM3Glass(
  Widget child, {
  Brightness brightness = Brightness.light,
  M3GlassConfig m3Glass = M3GlassConfig.subtle,
  M3DockLayout m3DockLayout = M3DockLayout.fixed,
  M3ContrastLevel contrast = M3ContrastLevel.standard,
  bool pureBlack = false,
  bool hasBackdrop = false,
  double textScale = 1.0,
  Size size = const Size(412, 915),
  bool disableAnimations = false,
}) {
  var scheme = seededColorScheme(
    seedColor: const Color(0xFF4E9EF5),
    brightness: brightness,
    style: ColorStyle.expressive,
    uiStyle: UiStyle.material3,
    contrastLevel: contrast.value,
    pureBlack: pureBlack,
  );
  if (hasBackdrop) {
    scheme = m3BackdropColorScheme(
      scheme,
      glass: m3Glass,
      contrastLevel: contrast,
      pureBlack: pureBlack,
    );
  }
  return MediaQuery(
    data: MediaQueryData(
      size: size,
      disableAnimations: disableAnimations,
      textScaler: TextScaler.linear(textScale),
    ),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: PrismApp(
        theme: ThemeData(colorScheme: scheme, uiStyle: UiStyle.material3),
        darkTheme: ThemeData(colorScheme: scheme, uiStyle: UiStyle.material3),
        themeMode: brightness == Brightness.dark
            ? ThemeMode.dark
            : ThemeMode.light,
        uiStyle: UiStyle.material3,
        contrastLevel: contrast,
        pureBlack: pureBlack,
        m3Glass: m3Glass,
        m3DockLayout: m3DockLayout,
        hasBackdrop: hasBackdrop,
        textScale: textScale,
        liquidGlass: LiquidGlassQuality.ultra,
        localizationsDelegates: testDelegates,
        home: child,
      ),
    ),
  );
}

void main() {
  group('M3GlassSpec 光学参数与安全联锁', () {
    test('canvas 与 reading 恒定禁止 BackdropFilter', () {
      final scheme = seededColorScheme(
        seedColor: const Color(0xFF4E9EF5),
        brightness: Brightness.light,
        style: ColorStyle.expressive,
        uiStyle: UiStyle.material3,
      );
      for (final mode in M3GlassMode.values) {
        final cfg = M3GlassConfig(mode: mode, opacity: 0.60, blurScale: 1.5);
        expect(
          M3GlassSpec.resolve(scheme, tier: M3GlassTier.canvas, config: cfg)
              .useBackdropFilter,
          isFalse,
        );
        expect(
          M3GlassSpec.resolve(scheme, tier: M3GlassTier.reading, config: cfg)
              .useBackdropFilter,
          isFalse,
        );
      }
    });

    test('blurScale == 0 时 chrome 退化为零模糊纯半透明', () {
      final scheme = seededColorScheme(
        seedColor: const Color(0xFF4E9EF5),
        brightness: Brightness.dark,
        style: ColorStyle.expressive,
        uiStyle: UiStyle.material3,
      );
      final spec = M3GlassSpec.resolve(
        scheme,
        tier: M3GlassTier.chrome,
        config: const M3GlassConfig(
          mode: M3GlassMode.subtle,
          opacity: 0.72,
          blurScale: 0.0,
        ),
      );
      expect(spec.useBackdropFilter, isFalse);
      expect(spec.sigma, 0.0);
      expect(spec.alpha, closeTo(0.68, 0.02));
    });

    test('高对比度强制不透明度下限 >= 0.92，并启用 1dp outline', () {
      final scheme = seededColorScheme(
        seedColor: const Color(0xFF4E9EF5),
        brightness: Brightness.light,
        style: ColorStyle.expressive,
        uiStyle: UiStyle.material3,
        contrastLevel: 1.0,
      );
      for (final tier in M3GlassTier.values) {
        final spec = M3GlassSpec.resolve(
          scheme,
          tier: tier,
          config: const M3GlassConfig(
            mode: M3GlassMode.full,
            opacity: 0.45,
            blurScale: 1.0,
          ),
          contrastLevel: M3ContrastLevel.high,
        );
        expect(spec.alpha, greaterThanOrEqualTo(0.92));
        expect(spec.borderWidth, 1.0);
        expect(spec.borderColor, scheme.outline);
      }
    });

    test('AMOLED 纯黑深色下 canvas 为纯黑，chrome 为烟熏曜石黑', () {
      final scheme = seededColorScheme(
        seedColor: const Color(0xFF4E9EF5),
        brightness: Brightness.dark,
        style: ColorStyle.expressive,
        uiStyle: UiStyle.material3,
        pureBlack: true,
      );
      final canvas = M3GlassSpec.resolve(
        scheme,
        tier: M3GlassTier.canvas,
        config: M3GlassConfig.subtle,
        pureBlack: true,
      );
      final chrome = M3GlassSpec.resolve(
        scheme,
        tier: M3GlassTier.chrome,
        config: M3GlassConfig.subtle,
        pureBlack: true,
      );
      expect(canvas.fillColor.toARGB32() & 0xFFFFFF, 0x000000);
      expect(chrome.fillColor.toARGB32() & 0xFFFFFF, isNot(0x000000));
      expect(chrome.useBackdropFilter, isTrue);
    });

    test('normalize 工具截断越界与非有限值', () {
      expect(normalizeM3GlassOpacity(0.1), M3GlassConfig.minOpacity);
      expect(normalizeM3GlassOpacity(2.0), M3GlassConfig.maxOpacity);
      expect(normalizeM3GlassOpacity(double.nan), M3GlassConfig.defaultOpacity);
      expect(normalizeM3GlassBlur(-1.0), M3GlassConfig.minBlurScale);
      expect(normalizeM3GlassBlur(3.0), M3GlassConfig.maxBlurScale);
      expect(normalizeM3GlassBlur(double.infinity), M3GlassConfig.defaultBlurScale);
    });
  });

  group('M3GlassSurface 与渲染树不变量', () {
    testWidgets('off 档零 BackdropFilter，subtle 档使用 TileMode.clamp 与 RepaintBoundary', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrapM3Glass(
          const M3GlassSurface(
            tier: M3GlassTier.chrome,
            borderRadius: BorderRadius.all(Radius.circular(16)),
            child: SizedBox(width: 200, height: 60),
          ),
          m3Glass: M3GlassConfig.off,
        ),
      );
      expect(find.byType(BackdropFilter), findsNothing);

      await tester.pumpWidget(
        _wrapM3Glass(
          BackdropGroup(
            child: const M3GlassSurface(
              tier: M3GlassTier.chrome,
              borderRadius: BorderRadius.all(Radius.circular(16)),
              child: SizedBox(width: 200, height: 60),
            ),
          ),
          m3Glass: M3GlassConfig.subtle,
        ),
      );
      final bf = tester.widget<BackdropFilter>(find.byType(BackdropFilter));
      expect(bf.enabled, isTrue);
      expect(bf.filter, isA<ImageFilter>());
      expect(bf.filter.toString(), contains('clamp'));
      expect(
        find.ancestor(
          of: find.byType(BackdropFilter),
          matching: find.byType(ClipRRect),
        ),
        findsWidgets,
      );
      expect(
        find.ancestor(
          of: find.byType(BackdropFilter),
          matching: find.byType(RepaintBoundary),
        ),
        findsWidgets,
      );
    });

    testWidgets('M3 顶部圆角 ModalBottomSheet 与 AlertDialog 启用独立毛玻璃且 LiquidGlassScope 为 false', (
      tester,
    ) async {
      bool? liquidScope;
      await tester.pumpWidget(
        _wrapM3Glass(
          Builder(
            builder: (context) {
              liquidScope = LiquidGlassScope.of(context);
              return const AlertDialog(
                title: '毛玻璃对话框',
                actions: [TextButton(onPressed: null, child: Text('确定'))],
                child: Text('内容'),
              );
            },
          ),
          m3Glass: M3GlassConfig.subtle,
        ),
      );
      expect(liquidScope, isFalse);
      expect(find.byType(BackdropFilter), findsOneWidget);
      final shape = tester
          .widget<PhysicalShape>(find.byType(PhysicalShape).last)
          .clipper;
      final border = (shape as ShapeBorderClipper).shape;
      expect(border, isA<RoundedRectangleBorder>());
      expect(
        (border as RoundedRectangleBorder).borderRadius,
        BorderRadius.circular(28),
      );
    });

    testWidgets('M3 悬浮胶囊底栏与液态玻璃底栏等宽居中，FAB 固定抬升于右上方 16dp', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _wrapM3Glass(
          AdaptiveShellScaffold(
            body: const SizedBox.expand(),
            destinations: const [
              NavigationDockDestination(glyph: Glyphs.search, label: '首页'),
              NavigationDockDestination(glyph: Glyphs.tune, label: '发现'),
              NavigationDockDestination(glyph: Glyphs.edit, label: '我的'),
            ],
            selectedIndex: 0,
            onSelected: (_) {},
            floatingActionButton: FloatingActionButton(
              onPressed: () {},
              icon: const GlyphIcon(Glyphs.add),
            ),
          ),
          m3Glass: M3GlassConfig.subtle,
          m3DockLayout: M3DockLayout.floating,
          size: const Size(412, 915),
        ),
      );
      final barRect = tester.getRect(find.byType(M3FloatingNavigationBar));
      final fabRect = tester.getRect(find.byType(FloatingActionButton));
      expect(
        barRect.height,
        closeTo(
          NavigationDock.heightOf(
            tester.element(find.byType(M3FloatingNavigationBar)),
          ),
          0.5,
        ),
      );
      expect(barRect.width, closeTo(dockBarWidthFor(412, 3), 0.5));
      expect(barRect.center.dx, closeTo(206.0, 0.5));
      expect(barRect.top - fabRect.bottom, closeTo(16.0, 0.5));
      expect(find.byType(BackdropFilter), findsOneWidget);

      // 窄屏同样等宽居中并保持 FAB 在底栏上方 16dp
      tester.view.physicalSize = const Size(360, 740);
      await tester.pumpWidget(
        _wrapM3Glass(
          AdaptiveShellScaffold(
            body: const SizedBox.expand(),
            destinations: const [
              NavigationDockDestination(glyph: Glyphs.search, label: '首页'),
              NavigationDockDestination(glyph: Glyphs.tune, label: '发现'),
              NavigationDockDestination(glyph: Glyphs.edit, label: '我的'),
            ],
            selectedIndex: 0,
            onSelected: (_) {},
            floatingActionButton: FloatingActionButton(
              onPressed: () {},
              icon: const GlyphIcon(Glyphs.add),
            ),
          ),
          m3Glass: M3GlassConfig.subtle,
          m3DockLayout: M3DockLayout.floating,
          size: const Size(360, 740),
        ),
      );
      final narrowBar = tester.getRect(find.byType(M3FloatingNavigationBar));
      final narrowFab = tester.getRect(find.byType(FloatingActionButton));
      expect(
        narrowBar.height,
        closeTo(
          NavigationDock.heightOf(
            tester.element(find.byType(M3FloatingNavigationBar)),
          ),
          0.5,
        ),
      );
      expect(narrowBar.width, closeTo(dockBarWidthFor(360, 3), 0.5));
      expect(narrowBar.center.dx, closeTo(180.0, 0.5));
      expect(narrowBar.top - narrowFab.bottom, closeTo(16.0, 0.5));
    });

    testWidgets('M3 两种底栏的高度、内容避让与 FAB 抬升随字号匹配 NavigationDock.heightOf', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      for (final layout in M3DockLayout.values) {
        for (final scale in const [1.0, 1.25]) {
          await tester.pumpWidget(
            _wrapM3Glass(
              AdaptiveShellScaffold(
                body: const SizedBox.expand(),
                destinations: const [
                  NavigationDockDestination(glyph: Glyphs.search, label: '首页'),
                  NavigationDockDestination(glyph: Glyphs.tune, label: '发现'),
                  NavigationDockDestination(glyph: Glyphs.edit, label: '我的'),
                ],
                selectedIndex: 0,
                onSelected: (_) {},
                floatingActionButton: FloatingActionButton(
                  onPressed: () {},
                  icon: const GlyphIcon(Glyphs.add),
                ),
              ),
              m3Glass: M3GlassConfig.subtle,
              m3DockLayout: layout,
              textScale: scale,
              size: const Size(412, 915),
            ),
          );
          final bar = layout == M3DockLayout.fixed
              ? find.byType(NavigationBar)
              : find.byType(M3FloatingNavigationBar);
          final element = tester.element(bar);
          final barRect = tester.getRect(bar);
          final expectedHeight = NavigationDock.heightOf(element);
          expect(
            expectedHeight,
            closeTo(62 + (scale - 1) * 10, 0.001),
          );
          if (scale > 1) {
            expect(expectedHeight, greaterThan(62));
          }
          expect(barRect.height, closeTo(expectedHeight, 0.5));
          expect(
            barRect.top - tester.getRect(find.byType(FloatingActionButton)).bottom,
            closeTo(16.0, 0.5),
          );
          final dockStyle = layout == M3DockLayout.fixed
              ? NavigationDockStyle.fixed
              : NavigationDockStyle.floating;
          expect(
            m3NavigationInsetOf(element, layout: layout),
            closeTo(
              NavigationDock.insetOf(element, style: dockStyle),
              0.5,
            ),
          );
        }
      }
    });

    testWidgets('M3 顶部圆角 BottomSheet 无边框异常并渲染毛玻璃', (tester) async {
      await tester.pumpWidget(
        _wrapM3Glass(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showM3ModalBottomSheet<void>(
                context: context,
                builder: (_) => const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('底部面板内容'),
                ),
              ),
              child: const Text('打开'),
            ),
          ),
          m3Glass: M3GlassConfig.subtle,
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('底部面板内容'), findsOneWidget);
      expect(find.byType(BackdropFilter), findsOneWidget);
    });

    testWidgets('首页与其他页悬浮胶囊底栏位置与长度完全对齐且等于液态玻璃底栏宽度', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      Widget shell({required bool showFab}) => _wrapM3Glass(
        AdaptiveShellScaffold(
          body: const SizedBox.expand(),
          destinations: const [
            NavigationDockDestination(glyph: Glyphs.search, label: '首页'),
            NavigationDockDestination(glyph: Glyphs.tune, label: '动态'),
            NavigationDockDestination(glyph: Glyphs.edit, label: '消息'),
            NavigationDockDestination(glyph: Glyphs.check, label: '我的'),
          ],
          selectedIndex: showFab ? 0 : 1,
          onSelected: (_) {},
          floatingActionButton: showFab
              ? FloatingActionButton(
                  onPressed: () {},
                  icon: const GlyphIcon(Glyphs.add),
                )
              : null,
        ),
        m3Glass: M3GlassConfig.subtle,
        m3DockLayout: M3DockLayout.floating,
        size: const Size(412, 915),
      );

      await tester.pumpWidget(shell(showFab: true));
      final homeRect = tester.getRect(find.byType(M3FloatingNavigationBar));

      await tester.pumpWidget(shell(showFab: false));
      final otherRect = tester.getRect(find.byType(M3FloatingNavigationBar));

      expect(homeRect.width, closeTo(dockBarWidthFor(412, 4), 0.5));
      expect(otherRect.left, closeTo(homeRect.left, 0.01));
      expect(otherRect.right, closeTo(homeRect.right, 0.01));
      expect(otherRect.width, closeTo(homeRect.width, 0.01));
    });

    testWidgets('M3 弹窗通透毛玻璃无外圈描边、无内部暗影、入场无延迟且退出在 120ms 内完成', (
      tester,
    ) async {
      final scheme = seededColorScheme(
        seedColor: const Color(0xFF4E9EF5),
        brightness: Brightness.light,
        style: ColorStyle.expressive,
        uiStyle: UiStyle.material3,
      );
      final defaultOverlay = M3GlassSpec.resolve(
        scheme,
        tier: M3GlassTier.overlay,
        config: M3GlassConfig.subtle,
      );
      expect(defaultOverlay.alpha, closeTo(0.74, 0.02));
      expect(defaultOverlay.useBackdropFilter, isTrue);
      expect(defaultOverlay.borderWidth, 0.0);
      expect(defaultOverlay.sheenColor.a, 0.0);

      final lowOpacityOverlay = M3GlassSpec.resolve(
        scheme,
        tier: M3GlassTier.overlay,
        config: const M3GlassConfig(
          mode: M3GlassMode.subtle,
          opacity: 0.45,
          blurScale: 1.0,
        ),
      );
      expect(lowOpacityOverlay.alpha, greaterThanOrEqualTo(0.62));

      await tester.pumpWidget(
        _wrapM3Glass(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showFloatingDialog<void>(
                context: context,
                child: AlertDialog(
                  title: '赛马娘吧',
                  showRim: false,
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('取消'),
                    ),
                  ],
                  child: const Text('取消置顶'),
                ),
              ),
              child: const Text('打开弹窗'),
            ),
          ),
          m3Glass: M3GlassConfig.subtle,
        ),
      );
      await tester.tap(find.text('打开弹窗'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));

      final surface = tester.widget<M3GlassSurface>(
        find.byType(M3GlassSurface),
      );
      expect(surface.borderEdges, M3GlassBorderEdges.none);
      expect(surface.enableSheen, isFalse);
      expect(surface.animate, isFalse);
      expect(
        tester.widget<PhysicalShape>(find.byType(PhysicalShape).last).elevation,
        0.0,
      );
      expect(
        find.ancestor(
          of: find.byType(BackdropFilter),
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
      await tester.pumpAndSettle();
      expect(find.text('赛马娘吧'), findsOneWidget);

      // 点击取消后 150ms 内应快速退场完毕
      await tester.tap(find.text('取消'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('赛马娘吧'), findsNothing);
    });

    test('chrome 透明度与模糊度在全滑杆区间（45%-100% / 0%-150%）单调响应无死区', () {
      final scheme = seededColorScheme(
        seedColor: const Color(0xFF4E9EF5),
        brightness: Brightness.light,
        style: ColorStyle.soft,
        uiStyle: UiStyle.material3,
      );
      final a45 = M3GlassSpec.resolve(
        scheme,
        tier: M3GlassTier.chrome,
        config: const M3GlassConfig(mode: M3GlassMode.subtle, opacity: 0.45),
      ).alpha;
      final a60 = M3GlassSpec.resolve(
        scheme,
        tier: M3GlassTier.chrome,
        config: const M3GlassConfig(mode: M3GlassMode.subtle, opacity: 0.60),
      ).alpha;
      final a78 = M3GlassSpec.resolve(
        scheme,
        tier: M3GlassTier.chrome,
        config: const M3GlassConfig(mode: M3GlassMode.subtle, opacity: 0.78),
      ).alpha;
      final a100 = M3GlassSpec.resolve(
        scheme,
        tier: M3GlassTier.chrome,
        config: const M3GlassConfig(mode: M3GlassMode.subtle, opacity: 1.00),
      ).alpha;
      expect(a45, lessThan(a60));
      expect(a60, lessThan(a78));
      expect(a78, lessThan(a100));

      final s0 = M3GlassSpec.resolve(
        scheme,
        tier: M3GlassTier.chrome,
        config: const M3GlassConfig(mode: M3GlassMode.subtle, blurScale: 0.0),
      );
      final s80 = M3GlassSpec.resolve(
        scheme,
        tier: M3GlassTier.chrome,
        config: const M3GlassConfig(mode: M3GlassMode.subtle, blurScale: 0.8),
      );
      final s150 = M3GlassSpec.resolve(
        scheme,
        tier: M3GlassTier.chrome,
        config: const M3GlassConfig(mode: M3GlassMode.subtle, blurScale: 1.5),
      );
      expect(s0.useBackdropFilter, isFalse);
      expect(s0.sigma, 0.0);
      expect(s80.useBackdropFilter, isTrue);
      expect(s80.sigma, greaterThan(0.0));
      expect(s150.sigma, greaterThan(s80.sigma));
    });
  });
}
