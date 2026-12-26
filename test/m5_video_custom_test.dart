import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_frosted/data/custom_font.dart';
import 'package:tieba_frosted/data/native_channels.dart';
import 'package:tieba_frosted/data/settings.dart';

void main() {
  group('M5 自定义字体魔数校验与配置持久化', () {
    test('isValidFontBytes 识别 TTF / OTF / Apple TTF / TTC 并拒绝非法数据', () {
      expect(
        CustomFontService.isValidFontBytes(
          Uint8List.fromList([0x00, 0x01, 0x00, 0x00, 0x00]),
        ),
        isTrue,
      );
      expect(
        CustomFontService.isValidFontBytes(
          Uint8List.fromList([0x4F, 0x54, 0x54, 0x4F, 0x00]), // OTTO
        ),
        isTrue,
      );
      expect(
        CustomFontService.isValidFontBytes(
          Uint8List.fromList([0x74, 0x72, 0x75, 0x65, 0x00]), // true
        ),
        isTrue,
      );
      expect(
        CustomFontService.isValidFontBytes(
          Uint8List.fromList([0x74, 0x74, 0x63, 0x66, 0x00]), // ttcf
        ),
        isTrue,
      );
      // PNG 头 / 空数据 / 短字节
      expect(
        CustomFontService.isValidFontBytes(
          Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D]),
        ),
        isFalse,
      );
      expect(CustomFontService.isValidFontBytes(Uint8List(0)), isFalse);
      expect(
        CustomFontService.isValidFontBytes(Uint8List.fromList([0x00, 0x01])),
        isFalse,
      );
    });

    test('FrostedSettings 持久化与清理 customFontPath / customFontName', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = FrostedSettings(await SharedPreferences.getInstance());
      expect(settings.customFontPath, isEmpty);
      expect(settings.customFontName, isEmpty);

      await settings.setCustomFont(path: '/tmp/LXGW.ttf', name: '霞鹜文楷');
      expect(settings.customFontPath, '/tmp/LXGW.ttf');
      expect(settings.customFontName, '霞鹜文楷');

      final reloaded = FrostedSettings(await SharedPreferences.getInstance());
      expect(reloaded.customFontPath, '/tmp/LXGW.ttf');
      expect(reloaded.customFontName, '霞鹜文楷');

      await reloaded.clearCustomFont();
      expect(reloaded.customFontPath, isEmpty);
      expect(reloaded.customFontName, isEmpty);
    });
  });

  group('M5 Android 桌面图标与 PiP Manifest 不变量', () {
    test('AppIconVariant.fromKey 完整映射 4 套款式并安全回退默认', () {
      expect(AppIconVariant.values, hasLength(4));
      expect(AppIconVariant.fromKey('default'), AppIconVariant.liquidBlue);
      expect(AppIconVariant.fromKey('white'), AppIconVariant.white);
      expect(AppIconVariant.fromKey('dark'), AppIconVariant.dark);
      expect(AppIconVariant.fromKey('mono'), AppIconVariant.mono);
      expect(AppIconVariant.fromKey('unknown'), AppIconVariant.liquidBlue);
    });

    test('AndroidManifest 保留 MainActivity 深链且 4 套 alias 默认仅启用 LauncherDefault', () {
      final manifest = File('android/app/src/main/AndroidManifest.xml')
          .readAsStringSync();
      expect(manifest, contains('android:supportsPictureInPicture="true"'));
      expect(manifest, contains('android.intent.action.VIEW'));
      expect(manifest, contains('android:name=".LauncherDefault"'));
      expect(manifest, contains('android:name=".LauncherWhite"'));
      expect(manifest, contains('android:name=".LauncherDark"'));
      expect(manifest, contains('android:name=".LauncherMono"'));

      final enabledMatches = RegExp(
        r'<activity-alias[\s\S]*?android:enabled="(true|false)"',
      ).allMatches(manifest).map((m) => m.group(1)).toList();
      expect(enabledMatches, ['true', 'false', 'false', 'false']);
    });
  });
}
