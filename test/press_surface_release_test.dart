import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:tieba_frosted/ui/localizations.dart';

/// 测试画布 800×600，按钮 200×100 居中落在 (300,250)–(500,350)。
const _center = Offset(400, 300);

Widget _host(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(800, 600)),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Center(
      child: SizedBox(
        width: 200,
        height: 100,
        child: ColoredBox(color: const Color(0xFF101010), child: child),
      ),
    ),
  ),
);

Widget _scrollHost(Widget child) => MediaQuery(
  data: const MediaQueryData(size: Size(800, 600)),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: ListView(
      children: [
        Padding(
          padding: const EdgeInsets.all(100),
          child: SizedBox(width: 400, height: 100, child: child),
        ),
        for (var i = 0; i < 8; i++)
          const SizedBox(
            height: 200,
            child: ColoredBox(color: Color(0xFF202020)),
          ),
      ],
    ),
  ),
);

Widget _surface({
  required WidgetStatesController states,
  required VoidCallback onPressed,
}) => PressSurface(
  fill: const Color(0xFF202020),
  shape: AppShape.all(12),
  statesController: states,
  onPressed: onPressed,
  child: const SizedBox.expand(),
);

bool _isPressed(WidgetStatesController states) =>
    states.value.contains(WidgetState.pressed);

void main() {
  testWidgets('长按后拖出按钮：按下态立即释放，不触发点击', (tester) async {
    final states = WidgetStatesController();
    addTearDown(states.dispose);
    var taps = 0;
    await tester.pumpWidget(
      _host(_surface(states: states, onPressed: () => taps++)),
    );

    final gesture = await tester.startGesture(_center);
    await tester.pump(const Duration(milliseconds: 200));
    expect(_isPressed(states), isTrue);

    await gesture.moveBy(const Offset(0, 150));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_isPressed(states), isFalse, reason: '拖出按钮后不应还亮着按下态');

    await gesture.up();
    await tester.pumpAndSettle();
    expect(_isPressed(states), isFalse);
    expect(taps, 0, reason: '拖出按钮松手不应触发点击');
  });

  testWidgets('普通点击仍触发一次并释放按下态', (tester) async {
    final states = WidgetStatesController();
    addTearDown(states.dispose);
    var taps = 0;
    await tester.pumpWidget(
      _host(_surface(states: states, onPressed: () => taps++)),
    );

    final gesture = await tester.startGesture(_center);
    await tester.pump(const Duration(milliseconds: 50));
    expect(_isPressed(states), isTrue);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(_isPressed(states), isFalse);
    expect(taps, 1);
  });

  testWidgets('滚动容器里的按钮长按拖动同样释放', (tester) async {
    final states = WidgetStatesController();
    addTearDown(states.dispose);
    await tester.pumpWidget(
      _scrollHost(_surface(states: states, onPressed: () {})),
    );

    final gesture = await tester.startGesture(const Offset(300, 150));
    await tester.pump(const Duration(milliseconds: 200));
    expect(_isPressed(states), isTrue);

    await gesture.moveBy(const Offset(0, 150));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_isPressed(states), isFalse);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(_isPressed(states), isFalse);
  });

  testWidgets('Prism 弹窗按钮（PressLook.none）长按拖动后释放按下态且不误触', (tester) async {
    var cancels = 0;
    var confirms = 0;
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3370FF)),
    );

    await tester.pumpWidget(
      PrismApp(
        theme: theme,
        localizationsDelegates: FrostedUiLocalizations.delegates,
        supportedLocales: const [Locale('zh', 'CN')],
        locale: const Locale('zh', 'CN'),
        home: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showFloatingDialog<void>(
                context: context,
                child: AlertDialog(
                  title: '测试弹窗',
                  actions: [
                    TextButton(
                      onPressed: () => cancels++,
                      child: const Text('取消'),
                    ),
                    TextButton(
                      onPressed: () => confirms++,
                      child: const Text('确定'),
                    ),
                  ],
                  child: const Text('正文'),
                ),
              ),
              child: const Text('打开弹窗'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开弹窗'));
    await tester.pumpAndSettle();

    final confirmBtn = find.ancestor(
      of: find.text('确定'),
      matching: find.byType(PressSurface),
    );
    final restFill = tester.widget<PressSurface>(confirmBtn).fill;
    final center = tester.getCenter(confirmBtn);

    // 1. 长按后拖出按钮外部
    final dragOut = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 220));
    final pressedFill = tester.widget<PressSurface>(confirmBtn).fill;
    expect(
      pressedFill,
      isNot(equals(restFill)),
      reason: '按下时弹窗按钮应切换为按下背景色',
    );
    await dragOut.moveBy(const Offset(0, 120));
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      tester.widget<PressSurface>(confirmBtn).fill,
      restFill,
      reason: '长按拖出弹窗按钮后背景色必须恢复未按下态',
    );
    await dragOut.up();
    await tester.pumpAndSettle();
    expect(tester.widget<PressSurface>(confirmBtn).fill, restFill);
    expect(confirms, 0);
    expect(cancels, 0);

    // 2. 长按后拖动超过 touchSlop（但仍停留在按钮矩形范围内）
    final dragInside = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 220));
    expect(tester.widget<PressSurface>(confirmBtn).fill, pressedFill);
    await dragInside.moveBy(const Offset(26, 0));
    await tester.pump(const Duration(milliseconds: 16));
    expect(
      tester.widget<PressSurface>(confirmBtn).fill,
      restFill,
      reason: '即使未离开按钮区域，超过滑动阈值也必须释放按下态',
    );
    await dragInside.up();
    await tester.pumpAndSettle();
    expect(tester.widget<PressSurface>(confirmBtn).fill, restFill);
    expect(confirms, 0);

    // 3. 拖动取消后仍可正常点击触发
    await tester.tap(find.text('确定'));
    await tester.pumpAndSettle();
    expect(confirms, 1);
  });

  testWidgets('PressLook.none 按钮松手后状态复位', (tester) async {
    final states = WidgetStatesController();
    addTearDown(states.dispose);
    var taps = 0;
    await tester.pumpWidget(
      _host(
        PressSurface(
          look: PressLook.none,
          fill: const Color(0xFF202020),
          shape: AppShape.all(12),
          statesController: states,
          onPressed: () => taps++,
          child: const SizedBox.expand(),
        ),
      ),
    );

    final gesture = await tester.startGesture(_center);
    await tester.pump(const Duration(milliseconds: 200));
    expect(_isPressed(states), isTrue);

    await gesture.moveBy(const Offset(0, 120));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_isPressed(states), isFalse);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(_isPressed(states), isFalse);
    expect(taps, 0);
  });
}
