import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'local_db.dart';

/// 本地自定义表情包仓库（SQLite `custom_stickers` + `<appSupportDir>/stickers/`）。
class StickerStore extends ChangeNotifier {
  StickerStore(this._db, {Directory? storageDirOverride})
    : _storageDirOverride = storageDirOverride;

  final LocalDb _db;
  final Directory? _storageDirOverride;

  List<CustomStickerRecord> _items = const [];
  final Set<String> _emptyGroups = {};
  bool _loaded = false;

  bool get loaded => _loaded;
  List<CustomStickerRecord> get items => _items;

  /// 所有分组名（含刚新建但尚未导入图片的分组），保序去重。
  List<String> get groups {
    final seen = <String>{};
    final out = <String>[];
    for (final s in _items) {
      if (s.groupName.isNotEmpty && seen.add(s.groupName)) {
        out.add(s.groupName);
      }
    }
    for (final g in _emptyGroups) {
      if (g.isNotEmpty && seen.add(g)) {
        out.add(g);
      }
    }
    return out;
  }

  List<CustomStickerRecord> stickersIn(String groupName) => [
    for (final s in _items)
      if (s.groupName == groupName) s,
  ];

  Future<Directory> _stickerDir() async {
    if (_storageDirOverride != null) {
      if (!await _storageDirOverride.exists()) {
        await _storageDirOverride.create(recursive: true);
      }
      return _storageDirOverride;
    }
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'stickers'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    _items = await _db.getCustomStickers();
    _loaded = true;
    notifyListeners();
  }

  void createGroup(String name) {
    final clean = name.trim();
    if (clean.isEmpty) return;
    if (groups.contains(clean)) return;
    _emptyGroups.add(clean);
    notifyListeners();
  }

  Future<int> importFiles({
    required String groupName,
    required List<File> files,
  }) async {
    final group = groupName.trim().isEmpty ? '默认' : groupName.trim();
    if (files.isEmpty) return 0;
    final dir = await _stickerDir();
    var added = 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < files.length; i++) {
      final src = files[i];
      if (!await src.exists()) continue;
      final rawExt = p.extension(src.path).toLowerCase();
      final ext = const {'.png', '.jpg', '.jpeg', '.gif', '.webp'}.contains(rawExt)
          ? rawExt
          : '.png';
      final fileName = 'stk_${now}_${i}_${src.hashCode & 0xFFFF}$ext';
      final destPath = p.join(dir.path, fileName);
      await src.copy(destPath);
      final baseName = p.basenameWithoutExtension(src.path);
      await _db.addCustomSticker(
        CustomStickerRecord(
          groupName: group,
          filePath: destPath,
          displayName: baseName,
          createdAt: now + i,
        ),
      );
      added++;
    }
    if (added > 0) {
      _emptyGroups.remove(group);
      await load(force: true);
    }
    return added;
  }

  Future<void> deleteSticker(CustomStickerRecord record) async {
    await _db.deleteCustomSticker(record.id);
    try {
      final f = File(record.filePath);
      if (await f.exists()) await f.delete();
    } on Object {
      // 文件已不存在时忽略。
    }
    await load(force: true);
  }

  Future<void> renameGroup(String oldName, String newName) async {
    final clean = newName.trim();
    if (clean.isEmpty || oldName == clean) return;
    if (_emptyGroups.remove(oldName)) {
      _emptyGroups.add(clean);
    }
    await _db.renameStickerGroup(oldName, clean);
    await load(force: true);
  }

  Future<void> deleteGroup(String groupName) async {
    final toRemove = stickersIn(groupName);
    _emptyGroups.remove(groupName);
    await _db.deleteStickerGroup(groupName);
    for (final s in toRemove) {
      try {
        final f = File(s.filePath);
        if (await f.exists()) await f.delete();
      } on Object {
        // 忽略本地文件清理异常。
      }
    }
    await load(force: true);
  }
}
