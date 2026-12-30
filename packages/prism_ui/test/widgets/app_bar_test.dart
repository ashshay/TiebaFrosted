import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

import '../helpers/test_app.dart';

Widget _host(Widget bar) {
  final scheme = seededColorScheme(
    seedColor: const Color(0xFF4E9EF5),
    brightness: Brightness.light,
    style: ColorStyle.soft,
    uiStyle: UiStyle.prism,
  );
  return MediaQuery(
    data: const MediaQueryData(size: Size(412, 200)),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: PrismApp(
        theme: ThemeData(colorScheme: scheme, uiStyle: UiStyle.prism),
        uiStyle: UiStyle.prism,
        localizationsDelegates: testDelegates,
        home: ViewScope(
          size: const Size(412, 200),
          isMobile: true,
          child: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(width: 412, height: 80, child: bar),
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('AppBar leadingWidth 与标题间距', () {
    testWidgets('默认 leading 槽位保持原宽度，标题间距仍为 16', (tester) async {
      final leadingKey = UniqueKey();
      final titleKey = UniqueKey();
      await tester.pumpWidget(
        _host(
          AppBar(
            leading: SizedBox(
              key: leadingKey,
              width: 48,
              height: 48,
              child: const SizedBox.expand(),
            ),
            title: SizedBox(key: titleKey, width: 100, height: 20),
          ),
        ),
      );

      final toolbar = tester.widget<NavigationToolbar>(
        find.byType(NavigationToolbar),
      );
      final leadingRect = tester.getRect(find.byKey(leadingKey));
      final titleRect = tester.getRect(find.byKey(titleKey));
      expect(toolbar.middleSpacing, NavigationToolbar.kMiddleSpacing);
      expect(leadingRect.width, closeTo(appBarLeadingWidth(true), 0.5));
      expect(
        titleRect.left - leadingRect.right,
        closeTo(NavigationToolbar.kMiddleSpacing, 0.5),
      );
    });

    testWidgets('leadingWidth 44 与 titleSpacing 4 同时生效', (tester) async {
      final leadingKey = UniqueKey();
      final titleKey = UniqueKey();
      await tester.pumpWidget(
        _host(
          AppBar(
            leading: SizedBox(
              key: leadingKey,
              width: 48,
              height: 48,
              child: const SizedBox.expand(),
            ),
            title: SizedBox(key: titleKey, width: 100, height: 20),
            leadingWidth: 44,
            titleSpacing: 4,
          ),
        ),
      );

      final toolbar = tester.widget<NavigationToolbar>(
        find.byType(NavigationToolbar),
      );
      final leadingRect = tester.getRect(find.byKey(leadingKey));
      final titleRect = tester.getRect(find.byKey(titleKey));
      expect(toolbar.middleSpacing, 4);
      expect(leadingRect.width, closeTo(44, 0.5));
      expect(titleRect.left - leadingRect.right, closeTo(4, 0.5));
    });

    testWidgets('没有 leading 时标题仍从默认 16dp 开始', (tester) async {
      final titleKey = UniqueKey();
      await tester.pumpWidget(
        _host(AppBar(title: SizedBox(key: titleKey, width: 100, height: 20))),
      );

      final toolbar = tester.widget<NavigationToolbar>(
        find.byType(NavigationToolbar),
      );
      final titleRect = tester.getRect(find.byKey(titleKey));
      expect(toolbar.middleSpacing, NavigationToolbar.kMiddleSpacing);
      final barRect = tester.getRect(find.byType(AppBar));
      expect(
        titleRect.left - barRect.left,
        closeTo(NavigationToolbar.kMiddleSpacing, 0.5),
      );
    });
  });
}
