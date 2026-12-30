import 'package:dio/dio.dart';
import 'package:flutter/material.dart' as material;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' hide PredictiveBackHost;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_frosted/core/html_text.dart';
import 'package:tieba_frosted/data/media_saver.dart';
import 'package:tieba_frosted/data/settings.dart';
import 'package:tieba_frosted/ui/localizations.dart';
import 'package:tieba_frosted/ui/nav.dart';
import 'package:tieba_frosted/ui/pages/image_viewer_page.dart';
import 'package:tieba_frosted/ui/predictive_back.dart';
import 'package:tieba_frosted/ui/theme.dart';

Future<GlobalKey<NavigatorState>> _pumpApp(
  WidgetTester tester, {
  bool armed = true,
  bool? canFallbackPop,
  double armExtent = double.infinity,
  Size size = const Size(412, 915),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final navKey = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    material.MaterialApp(
      navigatorKey: navKey,
      localizationsDelegates: const [
        ...FrostedUiLocalizations.delegates,
        material.DefaultMaterialLocalizations.delegate,
        DefaultWidgetsLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en', 'US')],
      locale: const Locale('en', 'US'),
      home: const material.Scaffold(body: Center(child: material.Text('root'))),
      builder: (context, child) => PredictiveBackEdgeDetector(
        armed: armed,
        canFallbackPop: canFallbackPop,
        armExtent: armExtent,
        child: child ?? const SizedBox.shrink(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  PredictiveBack.coordinator.resetForTest();
  return navKey;
}

/// 从边缘拖到 [to]，中途每一段都推进一帧，模拟真实手指轨迹。
Future<void> _dragFromEdge(
  WidgetTester tester, {
  required Offset from,
  required Offset to,
  int steps = 12,
  bool release = true,
}) async {
  final gesture = await tester.startGesture(from);
  await tester.pump();
  for (var i = 1; i <= steps; i++) {
    final t = i / steps;
    await gesture.moveTo(Offset.lerp(from, to, t)!);
    await tester.pump(const Duration(milliseconds: 16));
  }
  if (release) {
    await gesture.up();
    await tester.pump();
  }
}

/// 关掉页内的 DragBackRouteMixin，单独验边缘识别器。
///
/// 它本来就认“朝阅读方向的任意横拖”，会盖住识别器的接管判定，测试里必须
/// 隔离掉，否则量到的是它而不是边缘兜底。
CardPageRoute<void> _edgeOnlyRoute(Widget child) =>
    CardPageRoute<void>(builder: (_) => child, dragBackEnabled: false);

void main() {
  tearDown(() {
    PredictiveBack.coordinator.resetForTest();
    PredictiveBack.enabled = true;
  });

  group('应用内边缘兜底', () {
    testWidgets('左边缘向右拖，页面跟手', (tester) async {
      final navKey = await _pumpApp(tester);
      final route = _edgeOnlyRoute(const material.Text('page2'));
      navKey.currentState!.push(route);
      await tester.pumpAndSettle();
      expect(route.animation!.value, 1);

      await _dragFromEdge(
        tester,
        from: const Offset(4, 570),
        to: const Offset(200, 570),
        release: false,
      );
      // 跟手中：路由已离开满幅。
      expect(route.animation!.value, lessThan(1));
      expect(route.animation!.value, greaterThan(0));
    });

    testWidgets('拖过阈值提交后关闭', (tester) async {
      final navKey = await _pumpApp(tester);
      final route = _edgeOnlyRoute(const material.Text('page2'));
      navKey.currentState!.push(route);
      await tester.pumpAndSettle();

      await _dragFromEdge(
        tester,
        from: const Offset(4, 570),
        to: const Offset(320, 570),
      );
      await tester.pumpAndSettle();
      expect(find.text('page2'), findsNothing);
    });

    testWidgets('拖一点点松手，弹回不关闭', (tester) async {
      final navKey = await _pumpApp(tester);
      final route = _edgeOnlyRoute(const material.Text('page2'));
      navKey.currentState!.push(route);
      await tester.pumpAndSettle();

      await _dragFromEdge(
        tester,
        from: const Offset(4, 570),
        to: const Offset(40, 570),
        steps: 4,
      );
      await tester.pumpAndSettle();
      expect(find.text('page2'), findsOneWidget);
      expect(route.animation!.value, closeTo(1, 0.01));
    });

    testWidgets('右边缘向左拖同样跟手（ColorOS 右侧失效的回归）', (tester) async {
      final navKey = await _pumpApp(tester);
      final route = _edgeOnlyRoute(const material.Text('page2'));
      navKey.currentState!.push(route);
      await tester.pumpAndSettle();

      await _dragFromEdge(
        tester,
        from: const Offset(408, 570),
        to: const Offset(200, 570),
        release: false,
      );
      expect(route.animation!.value, lessThan(1));
    });

    testWidgets('右边缘拖过阈值提交后关闭', (tester) async {
      final navKey = await _pumpApp(tester);
      final route = _edgeOnlyRoute(const material.Text('page2'));
      navKey.currentState!.push(route);
      await tester.pumpAndSettle();

      await _dragFromEdge(
        tester,
        from: const Offset(408, 570),
        to: const Offset(60, 570),
      );
      await tester.pumpAndSettle();
      expect(find.text('page2'), findsNothing);
    });

    testWidgets('armed=false 时完全不接管', (tester) async {
      final navKey = await _pumpApp(tester, armed: false);
      final route = _edgeOnlyRoute(const material.Text('page2'));
      navKey.currentState!.push(route);
      await tester.pumpAndSettle();

      await _dragFromEdge(
        tester,
        from: const Offset(4, 570),
        to: const Offset(320, 570),
        release: false,
      );
      expect(route.animation!.value, 1);
      expect(find.text('page2'), findsOneWidget);
    });

    testWidgets('屏幕中部起手不接管', (tester) async {
      final navKey = await _pumpApp(tester);
      final route = _edgeOnlyRoute(const material.Text('page2'));
      navKey.currentState!.push(route);
      await tester.pumpAndSettle();

      await _dragFromEdge(
        tester,
        from: const Offset(200, 570),
        to: const Offset(400, 570),
        release: false,
      );
      expect(route.animation!.value, 1);
    });

    testWidgets('有限 200dp 条带之外仍不接管', (tester) async {
      final navKey = await _pumpApp(tester, armExtent: 200);
      final route = _edgeOnlyRoute(const material.Text('page2'));
      navKey.currentState!.push(route);
      await tester.pumpAndSettle();

      // 屏高 915，条带中心 0.62 → 567，半高 100 → 只认 467..667。
      await _dragFromEdge(
        tester,
        from: const Offset(4, 120),
        to: const Offset(320, 120),
        release: false,
      );
      expect(route.animation!.value, 1);
    });

    testWidgets('默认整屏条带在屏幕高位边缘也能接管', (tester) async {
      final navKey = await _pumpApp(tester);
      final route = _edgeOnlyRoute(const material.Text('page2'));
      navKey.currentState!.push(route);
      await tester.pumpAndSettle();

      await _dragFromEdge(
        tester,
        from: const Offset(4, 120),
        to: const Offset(320, 120),
        release: false,
      );
      expect(route.animation!.value, lessThan(1));
    });

    testWidgets('根页面处没有可返回目标，不接管也不崩', (tester) async {
      await _pumpApp(tester);
      expect(PredictiveBack.coordinator.resolveTarget(), isNull);
      await _dragFromEdge(
        tester,
        from: const Offset(4, 570),
        to: const Offset(320, 570),
      );
      await tester.pumpAndSettle();
      expect(find.text('root'), findsOneWidget);
    });

    testWidgets('RTL 下反向：从左边缘起手不算返回', (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        material.MaterialApp(
          navigatorKey: navKey,
          localizationsDelegates: const [
            ...FrostedUiLocalizations.delegates,
            material.DefaultMaterialLocalizations.delegate,
            DefaultWidgetsLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en', 'US')],
          locale: const Locale('en', 'US'),
          home: const material.Scaffold(
            body: Center(child: material.Text('root')),
          ),
          builder: (context, child) => Directionality(
            textDirection: TextDirection.rtl,
            child: PredictiveBackEdgeDetector(
              child: child ?? const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      PredictiveBack.coordinator.resetForTest();

      final route = _edgeOnlyRoute(const material.Text('page2'));
      navKey.currentState!.push(route);
      await tester.pumpAndSettle();

      // RTL 的返回边在右侧，从左边缘向右拖不该跟手。
      await _dragFromEdge(
        tester,
        from: const Offset(4, 570),
        to: const Offset(320, 570),
        release: false,
      );
      expect(route.animation!.value, 1);
    });

    testWidgets('全屏看图页右缘左滑可跟手关闭且不抢跑翻图，中部左滑仍正常翻图', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final settings = FrostedSettings(await SharedPreferences.getInstance());
      final navKey = GlobalKey<NavigatorState>();
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<FrostedSettings>.value(value: settings),
            Provider<MediaSaver>.value(value: MediaSaver(Dio())),
          ],
          child: PrismApp(
            navigatorKey: navKey,
            theme: frostedTheme(
              brightness: Brightness.light,
              accentArgb: defaultAccent.toARGB32(),
            ),
            darkTheme: frostedTheme(
              brightness: Brightness.dark,
              accentArgb: defaultAccent.toARGB32(),
            ),
            localizationsDelegates: FrostedUiLocalizations.delegates,
            supportedLocales: const [Locale('zh', 'CN')],
            locale: const Locale('zh', 'CN'),
            builder: (context, child) => ViewScope(
              size: const Size(412, 915),
              isMobile: true,
              child: PredictiveBackEdgeDetector(
                armed: true,
                canFallbackPop: true,
                child: child ?? const SizedBox.shrink(),
              ),
            ),
            home: const Center(child: Text('feed-root')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      PredictiveBack.coordinator.resetForTest();

      const imgs = [
        RichImageNode(url: '', originUrl: '', width: 300, height: 200),
        RichImageNode(url: '', originUrl: '', width: 300, height: 200),
        RichImageNode(url: '', originUrl: '', width: 300, height: 200),
      ];
      pushLightboxPage<void>(
        navKey.currentContext!,
        const ImageViewerPage(images: imgs),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerPage), findsOneWidget);
      expect(find.text('1 / 3'), findsOneWidget);

      // 屏幕中部左滑：照常翻到第 2 张，不触发边缘返回。
      await _dragFromEdge(
        tester,
        from: const Offset(240, 570),
        to: const Offset(60, 570),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerPage), findsOneWidget);
      expect(find.text('2 / 3'), findsOneWidget);

      // 右缘 24dp 带内左滑一半不松手：应停在第 2 张（不被看图器抢跑翻到第 3 张），且跟手关闭中。
      final gesture = await tester.startGesture(const Offset(408, 570));
      await tester.pump();
      for (var i = 1; i <= 8; i++) {
        await gesture.moveTo(
          Offset.lerp(const Offset(408, 570), const Offset(260, 570), i / 8)!,
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(PredictiveBack.coordinator.fallbackInProgress, isTrue);
      expect(find.text('2 / 3'), findsOneWidget);

      // 继续拖过提交阈值后松手：看图页关闭，回到底层页面。
      await gesture.moveTo(const Offset(80, 570));
      await tester.pump(const Duration(milliseconds: 16));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byType(ImageViewerPage), findsNothing);
      expect(find.text('feed-root'), findsOneWidget);
    });

    testWidgets('PopScope(canPop: false) 页面右缘左滑不再死区，达阈值后触发拦截回调', (
      tester,
    ) async {
      final navKey = await _pumpApp(tester, canFallbackPop: true);
      var intercepted = 0;
      final route = _edgeOnlyRoute(
        PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) intercepted++;
          },
          child: const material.Text('fullscreen-video'),
        ),
      );
      navKey.currentState!.push(route);
      await tester.pumpAndSettle();

      // 小幅拖动松手不触发。
      await _dragFromEdge(
        tester,
        from: const Offset(408, 570),
        to: const Offset(378, 570),
        steps: 4,
      );
      await tester.pumpAndSettle();
      expect(intercepted, 0);
      expect(route.animation!.value, 1, reason: '受拦截页面不应出现虚假缩放预览');

      // 拖过非预览返回阈值后松手：触发 PopScope 回调（如退出全屏 / 收起平板右栏）。
      await _dragFromEdge(
        tester,
        from: const Offset(408, 570),
        to: const Offset(280, 570),
      );
      await tester.pumpAndSettle();
      expect(intercepted, 1);
      expect(find.text('fullscreen-video'), findsOneWidget);
    });

    testWidgets('页面入场动画尚未结束时立刻右缘左滑仍能正常返回', (tester) async {
      final navKey = await _pumpApp(tester, canFallbackPop: true);
      final route = _edgeOnlyRoute(const material.Text('animating-page'));
      navKey.currentState!.push(route);
      // 只推进 60ms，此时进场弹簧仍在播放（controller.isAnimating == true）。
      await tester.pump(const Duration(milliseconds: 60));
      expect(route.animation!.value, lessThan(1));

      await _dragFromEdge(
        tester,
        from: const Offset(408, 570),
        to: const Offset(260, 570),
      );
      await tester.pumpAndSettle();
      expect(find.text('animating-page'), findsNothing);
    });

    testWidgets('宽屏平板右缘正常单手幅度左滑即可返回（跨度上限 240dp）', (tester) async {
      final navKey = await _pumpApp(
        tester,
        size: const Size(1097, 617),
        canFallbackPop: true,
      );
      final route = _edgeOnlyRoute(const material.Text('tablet-page'));
      navKey.currentState!.push(route);
      await tester.pumpAndSettle();

      // 在 1097dp 宽屏上从右缘左滑 150dp（旧实现 0.5*width=548dp 需要滑 292dp 才提交）。
      await _dragFromEdge(
        tester,
        from: const Offset(1092, 382),
        to: const Offset(942, 382),
      );
      await tester.pumpAndSettle();
      expect(find.text('tablet-page'), findsNothing);
    });

    testWidgets('右拇指轻度斜向弧线左滑可返回，靠右边缘竖滑列表不被劫持', (tester) async {
      final navKey = await _pumpApp(tester, canFallbackPop: true);
      final route = _edgeOnlyRoute(const material.Text('arc-page'));
      navKey.currentState!.push(route);
      await tester.pumpAndSettle();

      // 靠右缘纯竖向滚动：不应触发边缘返回。
      await _dragFromEdge(
        tester,
        from: const Offset(408, 570),
        to: const Offset(400, 420),
        release: false,
      );
      expect(route.animation!.value, 1);
      await tester.pumpAndSettle();

      // 自然右拇指微斜弧线（左 180 + 上 70）：应顺利跟手并提交返回。
      await _dragFromEdge(
        tester,
        from: const Offset(408, 570),
        to: const Offset(228, 500),
      );
      await tester.pumpAndSettle();
      expect(find.text('arc-page'), findsNothing);
    });

    testWidgets('左缘边缘兜底激活后与页内 DragBackRouteMixin 互斥，不双重驱动', (
      tester,
    ) async {
      final navKey = await _pumpApp(tester, canFallbackPop: true);
      final route = CardPageRoute<void>(
        builder: (_) => const material.Text('both-enabled'),
        dragBackEnabled: true,
      );
      navKey.currentState!.push(route);
      await tester.pumpAndSettle();

      await _dragFromEdge(
        tester,
        from: const Offset(4, 570),
        to: const Offset(120, 570),
        release: false,
      );
      expect(PredictiveBack.coordinator.fallbackInProgress, isTrue);
      expect(route.isDragBackActive, isFalse);
      expect(route.animation!.value, lessThan(1));
    });
  });

  group('档位联动', () {
    test('armed 变化会推给监听者', () async {
      expect(PredictiveBackCompat.armedListenable.value, isTrue);
      // 连续两次失败 → 保持/回到兜底档。
      for (var i = 0; i < PredictiveBackCompat.fallbackConfidence; i++) {
        PredictiveBackCompat.onProbe(
          const PredictiveBackProbe(
            hadTouch: true,
            updateCount: 0,
            maxProgress: 0,
            duration: Duration(milliseconds: 100),
            committed: true,
            fromSystem: true,
          ),
        );
      }
      expect(PredictiveBackCompat.armedListenable.value, isTrue);

      for (var i = 0; i < PredictiveBackCompat.nativeConfidence; i++) {
        PredictiveBackCompat.onProbe(
          const PredictiveBackProbe(
            hadTouch: true,
            updateCount: 5,
            maxProgress: 0.6,
            duration: Duration(milliseconds: 300),
            committed: true,
            fromSystem: true,
          ),
        );
      }
      expect(PredictiveBackCompat.armedListenable.value, isFalse);
    });
  });
}
