import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';

import '../../core/platform.dart';
import '../../data/backup_service.dart';
import '../../data/local_db.dart';
import '../../data/native_channels.dart';
import '../../data/settings.dart';
import '../../data/store.dart';
import '../widgets/common.dart';
import '../widgets/glyphs.dart';
import '../widgets/segmented_capsule.dart';

/// 脱敏配置与本地数据备份 / 恢复页（严格排除账号、BDUSS、STOKEN、Cookie 与 tbs）。
class BackupRestorePage extends StatefulWidget {
  const BackupRestorePage({super.key});

  @override
  State<BackupRestorePage> createState() => _BackupRestorePageState();
}

class _BackupRestorePageState extends State<BackupRestorePage> {
  final Set<BackupSection> _exportSections = {
    BackupSection.settings,
    BackupSection.blocks,
    BackupSection.topForums,
    BackupSection.remarks,
  };
  bool _busy = false;
  String _lastInfo = '';

  Future<void> _export() async {
    if (_busy || _exportSections.isEmpty) return;
    setState(() => _busy = true);
    try {
      final store = context.read<FrostedStore>();
      final db = context.read<LocalDb>();
      final jsonText = await BackupService.exportJson(
        prefs: store.prefs,
        db: db,
        store: store,
        sections: _exportSections,
      );
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .split('.')
          .first;
      final fileName = 'tiebafrosted-backup-$stamp.json';
      final bytes = Uint8List.fromList(utf8.encode(jsonText));

      if (frostedIsAndroid) {
        final saved = await NativeChannels.saveDocumentBytes(
          bytes: bytes,
          name: fileName,
          mimeType: 'application/json',
        );
        if (!mounted) return;
        if (saved) {
          setState(() => _lastInfo = '已导出 $fileName');
          showFrostedToast(context, '备份已导出');
        } else {
          await Clipboard.setData(ClipboardData(text: jsonText));
          if (!mounted) return;
          setState(() => _lastInfo = '未选择保存位置，已复制到剪贴板');
          showFrostedToast(context, '已复制脱敏备份 JSON 到剪贴板');
        }
      } else {
        final dir = await getApplicationSupportDirectory();
        final backupDir = Directory(p.join(dir.path, 'backups'));
        await backupDir.create(recursive: true);
        final outFile = File(p.join(backupDir.path, fileName));
        await outFile.writeAsBytes(bytes);
        if (!mounted) return;
        setState(() => _lastInfo = '已导出到：${outFile.path}');
        showFrostedToast(context, '已导出到 backups 目录');
      }
    } on Object catch (e) {
      if (mounted) {
        showFrostedToast(context, cleanError(e), level: BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyExportJson() async {
    if (_busy || _exportSections.isEmpty) return;
    setState(() => _busy = true);
    try {
      final store = context.read<FrostedStore>();
      final db = context.read<LocalDb>();
      final jsonText = await BackupService.exportJson(
        prefs: store.prefs,
        db: db,
        store: store,
        sections: _exportSections,
      );
      await Clipboard.setData(ClipboardData(text: jsonText));
      if (!mounted) return;
      setState(() => _lastInfo = '已复制脱敏备份 JSON（共 ${jsonText.length} 字符）');
      showFrostedToast(context, '已复制备份 JSON 到剪贴板');
    } on Object catch (e) {
      if (mounted) {
        showFrostedToast(context, cleanError(e), level: BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importFromFile() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      String? raw;
      if (frostedIsAndroid) {
        final picked = await NativeChannels.pickDocumentBytes(
          mimeTypes: const ['application/json', 'text/plain', '*/*'],
        );
        if (picked != null) {
          raw = utf8.decode(picked.bytes);
        }
      } else {
        final pasted = await _promptPasteJson();
        raw = pasted;
      }
      if (!mounted || raw == null || raw.trim().isEmpty) return;
      await _previewAndApply(raw);
    } on Object catch (e) {
      if (mounted) {
        showFrostedToast(context, '导入失败：${cleanError(e)}', level: BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importFromPaste() async {
    final raw = await _promptPasteJson();
    if (!mounted || raw == null || raw.trim().isEmpty) return;
    try {
      await _previewAndApply(raw);
    } on Object catch (e) {
      if (mounted) {
        showFrostedToast(context, '导入失败：${cleanError(e)}', level: BannerLevel.error);
      }
    }
  }

  Future<String?> _promptPasteJson() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return null;
    final initial = clip?.text?.trim().startsWith('{') == true
        ? clip!.text!.trim()
        : '';
    return showFloatingDialog<String>(
      context: context,
      child: _PasteJsonDialog(initial: initial),
    );
  }

  Future<void> _previewAndApply(String raw) async {
    final bundle = BackupService.parseJson(raw);
    final result = await showFloatingDialog<
      ({BackupImportMode mode, Set<BackupSection> sections})
    >(
      context: context,
      child: _ImportPreviewDialog(bundle: bundle),
    );
    if (result == null || result.sections.isEmpty || !mounted) return;
    final store = context.read<FrostedStore>();
    final db = context.read<LocalDb>();
    final settings = context.read<FrostedSettings>();
    final count = await BackupService.applyBackup(
      bundle: bundle,
      prefs: store.prefs,
      settings: settings,
      db: db,
      store: store,
      mode: result.mode,
      sections: result.sections,
    );
    if (!mounted) return;
    setState(() => _lastInfo = '已导入 $count 项配置/数据');
    showFrostedToast(context, '恢复完成（共应用 $count 项）');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return FrostedPage(
      title: '备份与恢复',
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          14,
          pageTopInset(context) + 8,
          14,
          MediaQuery.paddingOf(context).bottom + 24,
        ),
        children: [
          FrostedCard(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GlyphIcon(
                  FrostedGlyphs.shield,
                  size: 19,
                  color: scheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '备份采用严格白名单脱敏导出，绝不包含任何账号凭据（BDUSS、STOKEN、Cookie、tbs 或私信记录），可安全保存与跨设备恢复。',
                    style: AppTextStyle.footnote
                        .of(context)
                        .copyWith(color: scheme.onSurface),
                  ),
                ),
              ],
            ),
          ),
          const FrostedSectionTitle('选择导出内容'),
          FrostedSettingsGroup(
            children: [
              for (final section in BackupSection.values)
                FrostedListRow(
                  title: Text(section.label),
                  trailing: Switch(
                    value: _exportSections.contains(section),
                    onChanged: (on) => setState(() {
                      if (on) {
                        _exportSections.add(section);
                      } else {
                        _exportSections.remove(section);
                      }
                    }),
                  ),
                  onPressed: () => setState(() {
                    if (_exportSections.contains(section)) {
                      _exportSections.remove(section);
                    } else {
                      _exportSections.add(section);
                    }
                  }),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton(
                  onPressed: _busy || _exportSections.isEmpty ? null : _export,
                  child: Text(frostedIsAndroid ? '导出 JSON 文件' : '导出到本地目录'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy || _exportSections.isEmpty
                      ? null
                      : _copyExportJson,
                  child: const Text('复制 JSON'),
                ),
              ),
            ],
          ),
          const FrostedSectionTitle('从备份恢复'),
          FrostedSettingsGroup(
            children: [
              if (frostedIsAndroid)
                FrostedListRow(
                  leading: const GlyphIcon(FrostedGlyphs.download, size: 19),
                  title: const Text('选择备份文件导入'),
                  subtitle: const Text('解析后可预览模块数量并选择合并或覆盖'),
                  onPressed: _busy ? null : _importFromFile,
                ),
              FrostedListRow(
                leading: const GlyphIcon(FrostedGlyphs.copy, size: 19),
                title: const Text('粘贴 JSON 导入'),
                subtitle: const Text('自动读取剪贴板中的备份内容'),
                onPressed: _busy ? null : _importFromPaste,
              ),
            ],
          ),
          if (_lastInfo.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              _lastInfo,
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ],
      ),
    );
  }
}

class _PasteJsonDialog extends StatefulWidget {
  const _PasteJsonDialog({required this.initial});

  final String initial;

  @override
  State<_PasteJsonDialog> createState() => _PasteJsonDialogState();
}

class _PasteJsonDialogState extends State<_PasteJsonDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: '粘贴备份 JSON',
      hasFields: true,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(_ctrl.text),
          child: const Text('解析预览'),
        ),
      ],
      child: TextField(
        controller: _ctrl,
        autofocus: true,
        minLines: 4,
        maxLines: 8,
        decoration: const InputDecoration(hintText: '{"schemaVersion": 1, ...}'),
      ),
    );
  }
}

class _ImportPreviewDialog extends StatefulWidget {
  const _ImportPreviewDialog({required this.bundle});

  final BackupBundle bundle;

  @override
  State<_ImportPreviewDialog> createState() => _ImportPreviewDialogState();
}

class _ImportPreviewDialogState extends State<_ImportPreviewDialog> {
  BackupImportMode _mode = BackupImportMode.merge;
  late final Set<BackupSection> _selected = {
    for (final s in BackupSection.values)
      if (widget.bundle.hasSection(s)) s,
  };

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return AlertDialog(
      title: '确认恢复备份',
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: _selected.isEmpty
              ? null
              : () => Navigator.of(context).pop(
                  (mode: _mode, sections: Set<BackupSection>.from(_selected)),
                ),
          child: const Text('开始恢复'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.bundle.exportedAt.isNotEmpty)
            Text(
              '导出时间：${widget.bundle.exportedAt}',
              style: AppTextStyle.caption1
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
          const SizedBox(height: 10),
          FrostedSegmentedControl<BackupImportMode>(
            value: _mode,
            onChanged: (v) => setState(() => _mode = v),
            segments: const [
              (BackupImportMode.merge, '合并保留'),
              (BackupImportMode.overwrite, '覆盖所选'),
            ],
          ),
          const SizedBox(height: 10),
          for (final s in BackupSection.values)
            if (widget.bundle.hasSection(s))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${s.label}（${widget.bundle.countOf(s)} 项）',
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: scheme.onSurface),
                      ),
                    ),
                    Switch(
                      value: _selected.contains(s),
                      onChanged: (on) => setState(() {
                        if (on) {
                          _selected.add(s);
                        } else {
                          _selected.remove(s);
                        }
                      }),
                    ),
                  ],
                ),
              ),
          if (_selected.isEmpty)
            Text(
              '该备份文件中没有可恢复的内容。',
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}
