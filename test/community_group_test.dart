import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_frosted/ui/localizations.dart';
import 'package:tieba_frosted/ui/pages/community_group_page.dart';
import 'package:tieba_frosted/ui/pages/onboarding_page.dart';
import 'package:tieba_frosted/ui/settings_index.dart';
import 'package:tieba_frosted/ui/theme.dart';

import 'support/app_boot.dart';

Widget _host(FrostedSettings settings, Widget child) {
  return MultiProvider(
    providers: [ChangeNotifierProvider<FrostedSettings>.value(value: settings)],
    child: MediaQuery(
      data: const MediaQueryData(
        size: Size(412, 915),
        padding: EdgeInsets.only(top: 44, bottom: 24),
        viewPadding: EdgeInsets.only(top: 44, bottom: 24),
      ),
      child: PrismApp(
        theme: frostedTheme(brightness: Brightness.light, accentArgb: 0),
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
  });

  test('交流群提示标记持久化，设置搜索能直达', () async {
    final prefs = await SharedPreferences.getInstance();
    final settings = FrostedSettings(prefs);
    expect(settings.communityGroupPromptSeen, isFalse);

    settings.applyCommunityGroupPromptSeen(true);
    final reloaded = FrostedSettings(await SharedPreferences.getInstance());
    expect(reloaded.communityGroupPromptSeen, isTrue);

    expect(
      searchSettingsIndex('交流群').map((entry) => entry.title),
      contains('软件交流群'),
    );
    expect(
      searchSettingsIndex('软件交流群').map((entry) => entry.title),
      contains('软件交流群'),
    );
    expect(
      searchSettingsIndex('1015923440').map((entry) => entry.title),
      contains('软件交流群'),
    );
  });

  testWidgets('软件交流群页面显示群名群号与高清头像，复制按钮写入剪贴板', (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final settings = FrostedSettings(await SharedPreferences.getInstance());
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpWidget(_host(settings, const CommunityGroupPage()));
    await tester.pumpAndSettle();

    expect(find.text(communityGroupName), findsOneWidget);
    expect(find.text(communityGroupNumber), findsOneWidget);
    final avatar = tester.widget<Image>(
      find.byKey(const ValueKey('community-group-avatar-96')),
    );
    expect((avatar.image as AssetImage).assetName, communityGroupAvatarAsset);
    await tester.tap(find.byKey(const ValueKey('community-group-copy')));
    await tester.pumpAndSettle();

    final writes = calls
        .where((call) => call.method == 'Clipboard.setData')
        .toList();
    expect(writes, hasLength(1));
    expect((writes.single.arguments as Map)['text'], communityGroupNumber);
  });

  testWidgets('首次启动在欢迎页结束后弹一次交流群提示，可复制群号且不重复弹', (tester) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        calls.add(call);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    final settings = await bootFrostedApp(
      tester,
      prefs: {
        'v2_welcome_shown': false,
        'community_group_prompt_seen': false,
        'auto_check_updates': false,
      },
    );

    expect(find.byType(OnboardingPage), findsOneWidget);
    expect(find.text('软件交流群'), findsNothing);
    expect(settings.communityGroupPromptSeen, isFalse);

    await settings.setV2WelcomeShown(true);
    await tester.pumpAndSettle();

    expect(find.text('软件交流群'), findsOneWidget);
    expect(find.text('群号 $communityGroupNumber'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('community-group-avatar-64')),
      findsOneWidget,
    );
    expect(settings.communityGroupPromptSeen, isTrue);

    await tester.tap(find.byKey(const ValueKey('community-group-dialog-copy')));
    await tester.pumpAndSettle();

    final writes = calls
        .where((call) => call.method == 'Clipboard.setData')
        .toList();
    expect(writes, hasLength(1));
    expect((writes.single.arguments as Map)['text'], communityGroupNumber);
    expect(find.text('软件交流群'), findsNothing);

    await tester.pump(const Duration(seconds: 1));
    expect(find.text('软件交流群'), findsNothing);
  });

  testWidgets('已展示过交流群提示后再次启动不再弹出', (tester) async {
    await bootFrostedApp(
      tester,
      prefs: {
        'community_group_prompt_seen': true,
        'auto_check_updates': false,
      },
    );
    expect(find.text('软件交流群'), findsNothing);
  });
}
