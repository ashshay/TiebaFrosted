import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 自定义阅读字体管理（TTF / OTF / TTC 魔数校验 + 动态 `FontLoader` 热加载）。
abstract final class CustomFontService {
  static const String fontFamily = 'FrostedCustomFont';
  static String? _loadedFamily;
  static String _loadedPath = '';

  /// 当前真正加载成功的字体家族名（未加载或加载失败时返回 `null`）。
  static String? get activeFontFamily => _loadedFamily;

  /// 校验字体文件头魔数：`00 01 00 00` (TTF), `OTTO` (OTF), `true` (Apple TTF), `ttcf` (TTC)。
  static bool isValidFontBytes(Uint8List bytes) {
    if (bytes.length < 4) return false;
    final b0 = bytes[0];
    final b1 = bytes[1];
    final b2 = bytes[2];
    final b3 = bytes[3];
    // TrueType (0x00010000)
    if (b0 == 0x00 && b1 == 0x01 && b2 == 0x00 && b3 == 0x00) return true;
    // OpenType CFF ('OTTO')
    if (b0 == 0x4F && b1 == 0x54 && b2 == 0x54 && b3 == 0x4F) return true;
    // Apple TrueType ('true')
    if (b0 == 0x74 && b1 == 0x72 && b2 == 0x75 && b3 == 0x65) return true;
    // TrueType Collection ('ttcf')
    if (b0 == 0x74 && b1 == 0x74 && b2 == 0x63 && b3 == 0x66) return true;
    return false;
  }

  static Future<Directory> _fontsDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'fonts'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 将选中的字体字节校验并写入 `<appSupportDir>/fonts/`，随后热加载。
  static Future<({String path, String name})> installAndLoad({
    required Uint8List bytes,
    required String originalName,
  }) async {
    if (!isValidFontBytes(bytes)) {
      throw const FormatException('不支持的字体格式，请选择有效的 TTF / OTF / TTC 字体文件');
    }
    final dir = await _fontsDir();
    final rawExt = p.extension(originalName).toLowerCase();
    final ext = const {'.ttf', '.otf', '.ttc'}.contains(rawExt) ? rawExt : '.ttf';
    final dest = File(
      p.join(dir.path, 'custom_${DateTime.now().millisecondsSinceEpoch}$ext'),
    );
    await dest.writeAsBytes(bytes, flush: true);
    final ok = await loadFromPath(dest.path);
    if (!ok) {
      try {
        await dest.delete();
      } on Object {
        // ignore cleanup error
      }
      throw const FormatException('字体引擎加载失败，请换一个字体文件重试');
    }
    final display = p.basenameWithoutExtension(originalName).trim();
    return (path: dest.path, name: display.isEmpty ? '自定义字体' : display);
  }

  /// 从磁盘路径热加载字体（启动时或切换时调用）；失败安全回退默认字体。
  static Future<bool> loadFromPath(String path) async {
    final clean = path.trim();
    if (clean.isEmpty) {
      _loadedFamily = null;
      _loadedPath = '';
      return false;
    }
    if (_loadedFamily == fontFamily && _loadedPath == clean) return true;
    try {
      final file = File(clean);
      if (!await file.exists()) {
        _loadedFamily = null;
        _loadedPath = '';
        return false;
      }
      final bytes = await file.readAsBytes();
      if (!isValidFontBytes(bytes)) {
        _loadedFamily = null;
        _loadedPath = '';
        return false;
      }
      final loader = FontLoader(fontFamily)
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
      _loadedFamily = fontFamily;
      _loadedPath = clean;
      return true;
    } on Object catch (e) {
      debugPrint('CustomFontService.loadFromPath failed: $e');
      _loadedFamily = null;
      _loadedPath = '';
      return false;
    }
  }

  static Future<void> clear(String? path) async {
    _loadedFamily = null;
    _loadedPath = '';
    if (path == null || path.trim().isEmpty) return;
    try {
      final file = File(path.trim());
      if (await file.exists()) await file.delete();
    } on Object {
      // ignore cleanup error
    }
  }
}
