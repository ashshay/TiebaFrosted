import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tieba_frosted/data/oksign_notifier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('iOS can request permission after deferred initialization', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    IOSFlutterLocalNotificationsPlugin.registerWith();
    const channel = MethodChannel('dexterous.com/flutter/local_notifications');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    var granted = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'initialize':
          // Darwin reports false when initialization does not request permission.
          return false;
        case 'checkPermissions':
          return {'isEnabled': granted};
        case 'requestPermissions':
          granted = true;
          return true;
        case 'show':
          return null;
        default:
          throw MissingPluginException(call.method);
      }
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      channel.setMethodCallHandler(null);
      debugDefaultTargetPlatformOverride = null;
    });

    expect(await noticeNotifier.ensureReady(), isFalse);
    expect(await noticeNotifier.requestPermission(), isTrue);

    await okSignNotifier.show(title: '正在签到', text: '进度', ongoing: true);
    await okSignNotifier.show(title: '签到完成', text: '结果');

    expect(calls.map((call) => call.method), [
      'initialize',
      'checkPermissions',
      'requestPermissions',
      'checkPermissions',
      'show',
    ]);
    expect((calls.last.arguments as Map)['title'], '签到完成');
  });
}
