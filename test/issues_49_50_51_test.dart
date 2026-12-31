import 'package:flutter/material.dart' as material;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_frosted/data/settings.dart';
import 'package:tieba_frosted/ui/localizations.dart';
import 'package:tieba_frosted/ui/theme.dart';
import 'package:tieba_frosted/ui/widgets/capsule_tab_strip.dart';
import 'package:tieba_frosted/ui/widgets/common.dart';
import 'package:tieba_frosted/ui/widgets/frosted_half_sheet.dart';
import 'package:tieba_frosted/ui/widgets/profile_header.dart';
import 'package:tieba_frosted/ui/widgets/segmented_capsule.dart';

Future<FrostedSettings> _settings([Map<String, Object> values = const {}]) async {
  SharedPreferences.setMockInitialValues(values);
  return FrostedSettings(await SharedPreferences.getInstance());
}

Widget _app({
  required FrostedSettings settings,
  required Widget child,
  UiStyle uiStyle = UiStyle.prism,
  bool backdrop = false,
  LiquidGlassQuality? quality = LiquidGlassQuality.standard,
  WidgetBuilder? routeBackdrop,
}) {
  final light = frostedTheme(
    brightness: Brightness.light,
    accentArgb: defaultAccent.toARGB32(),
    uiStyle: uiStyle,
    backdrop: backdrop,
  );
  final dark = frostedTheme(
    brightness: Brightness.dark,
    accentArgb: defaultAccent.toARGB32(),
    uiStyle: uiStyle,
    backdrop: backdrop,
  );
  return ChangeNotifierProvider<FrostedSettings>.value(
    value: settings,
    child: PrismApp(
      theme: light,
      darkTheme: dark,
      uiStyle: uiStyle,
      hasBackdrop: backdrop,
      liquidGlass: uiStyle == UiStyle.material3 ? null : quality,
      localizationsDelegates: FrostedUiLocalizations.delegates,
      supportedLocales: const [Locale('zh', 'CN')],
      locale: const Locale('zh', 'CN'),
      builder: (context, inner) {
        final content = ViewScope(
          size: MediaQuery.sizeOf(context),
          isMobile: true,
          child: inner ?? const SizedBox.shrink(),
        );
        if (routeBackdrop == null) return content;
        return RouteBackdropScope(builder: routeBackdrop, child: content);
      },
      home: child,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Issue #49 自定义背景图转场防叠影', () {
    test('CardPageRoute 在半透明背景模式下 settledFillOf 为全透明，避免双重叠加', () {
      final route = CardPageRoute<void>(builder: (_) => const SizedBox());
      expect(route.settledFillOf(const Color(0xB3000000)).a, 0.0);
      expect(route.settledFillOf(const Color(0xFF112233)), const Color(0xFF112233));
    });

    testWidgets('Prism CardPageRoute 推入动画期间绘制背景层，落定后移除背景层', (tester) async {
      final settings = await _settings();
      var backdropBuilds = 0;
      await tester.pumpWidget(
        _app(
          settings: settings,
          backdrop: true,
          routeBackdrop: (_) {
            backdropBuilds++;
            return const ColoredBox(
              key: ValueKey('route-backdrop-layer'),
              color: Color(0xFF102030),
            );
          },
          child: Builder(
            builder: (context) => PrismScaffold(
              bar: const ZeroAppBar(),
              body: Center(
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      CardPageRoute<void>(
                        builder: (_) => const PrismScaffold(
                          bar: ZeroAppBar(),
                          body: Center(child: Text('子页面')),
                        ),
                      ),
                    );
                  },
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        find.byKey(const ValueKey('route-backdrop-layer')),
        findsOneWidget,
        reason: '页面推入移动期间必须绘制背景层阻隔底页文字透出',
      );
      expect(backdropBuilds, greaterThan(0));

      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('route-backdrop-layer')),
        findsNothing,
        reason: '页面落定后移除多余背景层，由根背景透出',
      );
    });

    testWidgets('M3 SharedAxisPageRoute 在自定义背景模式下推入期间执行先退后进不叠影', (tester) async {
      final settings = await _settings({'ui_style': UiStyle.material3.index});
      await tester.pumpWidget(
        _app(
          settings: settings,
          uiStyle: UiStyle.material3,
          backdrop: true,
          routeBackdrop: (_) => const ColoredBox(color: Color(0xFF102030)),
          child: Builder(
            builder: (context) => PrismScaffold(
              bar: const ZeroAppBar(),
              body: Center(
                child: FilledButton(
                  onPressed: () {
                    Navigator.of(context).push(
                      SharedAxisPageRoute<void>(
                        builder: (_) => const PrismScaffold(
                          bar: ZeroAppBar(),
                          body: Center(child: Text('子页面')),
                        ),
                      ),
                    );
                  },
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));

      // 前段转场时新旧页面至少有一方处于淡出/等待淡入态，避免两层半透明文字同时满不透明度叠加。
      final opacities = tester
          .widgetList<Opacity>(find.byType(Opacity))
          .map((w) => w.opacity)
          .toList();
      expect(opacities.any((o) => o < 0.99), isTrue);

      await tester.pumpAndSettle();
      expect(find.text('子页面'), findsOneWidget);
    });
  });

  group('Issue #51 Prism 液态玻璃补全', () {
    testWidgets('FrostedGlassFab 随液态玻璃档位、blurEffects 与 crystal 样式联动', (tester) async {
      final settings = await _settings({
        'liquid_glass': LiquidGlassLevel.standard.index,
        'dock_glass_style': DockGlassPreset.crystal.index,
        'dock_frost_amount': 0.0,
        'blur_effects': true,
      });

      await tester.pumpWidget(
        _app(
          settings: settings,
          quality: settings.liquidGlassQuality,
          child: PrismScaffold(
            bar: const ZeroAppBar(),
            body: Center(
              child: FrostedGlassFab(
                onPressed: () {},
                icon: const SizedBox(width: 20, height: 20),
                label: const Text('发帖'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final glassFinder = find.byType(LiquidGlass);
      expect(glassFinder, findsOneWidget);
      final crystalGlass = tester.widget<LiquidGlass>(glassFinder);
      expect(
        crystalGlass.style.blur,
        0.0,
        reason: '清透液态玻璃 0% 磨砂时 FAB 不应再强行模糊',
      );
      expect(crystalGlass.style.haze, 0.0);

      // 关闭模糊开关后应退回普通 FAB，不再渲染 LiquidGlass。
      await settings.setBlurEffects(false);
      await tester.pump();
      expect(find.byType(LiquidGlass), findsNothing);
      expect(find.byType(FloatingActionButton), findsOneWidget);

      // 恢复模糊并关闭液态玻璃档位：同样退回普通 FAB。
      await settings.setBlurEffects(true);
      await settings.setLiquidGlass(LiquidGlassLevel.off);
      await tester.pumpWidget(
        _app(
          settings: settings,
          quality: settings.liquidGlassQuality,
          child: PrismScaffold(
            bar: const ZeroAppBar(),
            body: Center(
              child: FrostedGlassFab(
                onPressed: () {},
                icon: const SizedBox(width: 20, height: 20),
                label: const Text('发帖'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(LiquidGlass), findsNothing);
      expect(find.byType(FloatingActionButton), findsOneWidget);
    });

    testWidgets('FrostedGlassBar 底栏与 FrostedGlassPillSurface 遵循液态玻璃设置', (tester) async {
      final settings = await _settings({
        'liquid_glass': LiquidGlassLevel.standard.index,
        'dock_glass_style': DockGlassPreset.crystal.index,
        'dock_frost_amount': 0.0,
        'blur_effects': true,
      });

      await tester.pumpWidget(
        _app(
          settings: settings,
          quality: settings.liquidGlassQuality,
          child: PrismScaffold(
            bar: const ZeroAppBar(),
            foot: const FrostedGlassBar(
              isBottomBar: true,
              child: SizedBox(height: 52, width: double.infinity),
            ),
            body: Center(
              child: FrostedGlassPillSurface(
                borderRadius: BorderRadius.circular(23),
                child: const SizedBox(width: 46, height: 46),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(LiquidGlass), findsNWidgets(2));
      for (final glass in tester.widgetList<LiquidGlass>(find.byType(LiquidGlass))) {
        expect(glass.style.blur, 0.0);
        expect(glass.style.haze, 0.0);
      }
    });

    testWidgets('FrostedHalfSheetRoute 在 Prism 液态玻璃下使用 LiquidGlass 弹窗材质', (tester) async {
      final settings = await _settings({
        'liquid_glass': LiquidGlassLevel.standard.index,
      });
      await tester.pumpWidget(
        _app(
          settings: settings,
          quality: settings.liquidGlassQuality,
          child: Builder(
            builder: (context) => PrismScaffold(
              bar: const ZeroAppBar(),
              body: Center(
                child: FilledButton(
                  onPressed: () {
                    showFrostedHalfSheet<void>(
                      context: context,
                      builder: (_) => const SizedBox(
                        height: 120,
                        child: Center(child: Text('回复窗口')),
                      ),
                    );
                  },
                  child: const Text('弹起'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('弹起'));
      await tester.pumpAndSettle();

      expect(find.text('回复窗口'), findsOneWidget);
      final sheetCard = find.byKey(const ValueKey('frosted-half-sheet-card'));
      expect(sheetCard, findsOneWidget);
      expect(tester.widget(sheetCard), isA<LiquidGlass>());
    });

    testWidgets('CapsuleTabStrip 与 FrostedSegmentedControl 在 glass=true 时使用 LiquidGlass', (tester) async {
      final settings = await _settings({
        'liquid_glass': LiquidGlassLevel.standard.index,
        'dock_glass_style': DockGlassPreset.crystal.index,
        'dock_frost_amount': 0.0,
      });
      await tester.pumpWidget(
        _app(
          settings: settings,
          quality: settings.liquidGlassQuality,
          child: PrismScaffold(
            bar: const ZeroAppBar(),
            body: FrostedFloatingTabBody(
              tabBar: FrostedSegmentedControl<int>(
                value: 0,
                glass: true,
                onChanged: (_) {},
                segments: const [(0, '贴吧'), (1, '帖子'), (2, '吧友')],
              ),
              bodyBuilder: (context, topInset) => Column(
                children: [
                  SizedBox(height: topInset),
                  CapsuleTabStrip<int>(
                    value: 0,
                    glass: true,
                    onChanged: (_) {},
                    tabs: const [
                      CapsuleTabItem(value: 0, label: '最新'),
                      CapsuleTabItem(value: 1, label: '热门'),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(LiquidGlass), findsNWidgets(2));
      expect(find.byType(material.Scaffold), findsNothing);
    });
  });
}
