import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';

import '../../data/local_db.dart';
import '../../data/sticker_store.dart';
import '../widgets/common.dart';
import '../widgets/glyphs.dart';
import '../widgets/press_scale.dart';

/// 本地自定义表情包管理页：支持新建/重命名/删除分组、批量从相册导入与单张移除。
class StickerManagePage extends StatefulWidget {
  const StickerManagePage({super.key});

  @override
  State<StickerManagePage> createState() => _StickerManagePageState();
}

class _StickerManagePageState extends State<StickerManagePage> {
  String _selectedGroup = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final store = context.read<StickerStore>();
      unawaited(
        store.load().then((_) {
          if (!mounted) return;
          if (_selectedGroup.isEmpty && store.groups.isNotEmpty) {
            setState(() => _selectedGroup = store.groups.first);
          }
        }),
      );
    });
  }

  Future<void> _createGroup() async {
    final name = await showFrostedInputDialog(
      context,
      title: '新建表情分组',
      hint: '例如：常用梗图',
      confirmText: '创建',
    );
    final clean = name?.trim() ?? '';
    if (clean.isEmpty || !mounted) return;
    context.read<StickerStore>().createGroup(clean);
    setState(() => _selectedGroup = clean);
  }

  Future<void> _renameGroup(String group) async {
    final name = await showFrostedInputDialog(
      context,
      title: '重命名分组',
      initial: group,
      hint: '输入新的分组名',
      confirmText: '保存',
    );
    final clean = name?.trim() ?? '';
    if (clean.isEmpty || clean == group || !mounted) return;
    await context.read<StickerStore>().renameGroup(group, clean);
    if (!mounted) return;
    setState(() => _selectedGroup = clean);
  }

  Future<void> _deleteGroup(String group) async {
    final ok = await showFrostedConfirm(
      context,
      title: '删除分组「$group」？',
      message: '会同时移除该分组下的本地表情副本。',
      confirmText: '删除',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final store = context.read<StickerStore>();
    await store.deleteGroup(group);
    if (!mounted) return;
    setState(() {
      _selectedGroup = store.groups.isNotEmpty ? store.groups.first : '';
    });
  }

  Future<void> _importImages(String group) async {
    final target = group.isEmpty ? '默认' : group;
    try {
      final picked = await ImagePicker().pickMultiImage(limit: 30);
      if (picked.isEmpty || !mounted) return;
      final store = context.read<StickerStore>();
      final added = await store.importFiles(
        groupName: target,
        files: [for (final x in picked) File(x.path)],
      );
      if (!mounted) return;
      setState(() => _selectedGroup = target);
      showFrostedToast(context, '已导入 $added 张表情到「$target」');
    } on Object catch (e) {
      if (mounted) {
        showFrostedToast(context, cleanError(e), level: BannerLevel.error);
      }
    }
  }

  Future<void> _deleteSticker(CustomStickerRecord record) async {
    final ok = await showFrostedConfirm(
      context,
      title: '移除这张表情？',
      message: '只会删除应用内保存的副本，不会动相册原图。',
      confirmText: '移除',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    await context.read<StickerStore>().deleteSticker(record);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final store = context.watch<StickerStore>();
    final groups = store.groups;
    final activeGroup = groups.contains(_selectedGroup)
        ? _selectedGroup
        : (groups.isNotEmpty ? groups.first : '');
    final stickers = activeGroup.isEmpty
        ? const <CustomStickerRecord>[]
        : store.stickersIn(activeGroup);

    return FrostedPage(
      title: '自定义表情包',
      actions: [
        IconButton(
          onPressed: _createGroup,
          tooltip: '新建分组',
          icon: const GlyphIcon(FrostedGlyphs.add, size: 22),
        ),
        IconButton(
          onPressed: () => unawaited(_importImages(activeGroup)),
          tooltip: '导入表情',
          icon: const GlyphIcon(FrostedGlyphs.image, size: 20),
        ),
      ],
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          14,
          pageTopInset(context) + 8,
          14,
          MediaQuery.paddingOf(context).bottom + 24,
        ),
        children: [
          if (groups.isNotEmpty) ...[
            SizedBox(
              height: 36,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: groups.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, idx) {
                  final g = groups[idx];
                  final selected = g == activeGroup;
                  return FrostedTapSurface(
                    onPressed: () => setState(() => _selectedGroup = g),
                    radius: 18,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected
                            ? scheme.primaryContainer
                            : SurfaceLevel.card.colorOf(scheme),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Text(
                        g,
                        style: AppTextStyle.caption1.of(context).copyWith(
                          color: selected
                              ? scheme.onPrimaryContainer
                              : scheme.onSurface,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '$activeGroup（${stickers.length}）',
                    style: AppTextStyle.headline.of(context),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () => _renameGroup(activeGroup),
                  icon: const GlyphIcon(FrostedGlyphs.edit, size: 15),
                  label: const Text('重命名'),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () => _deleteGroup(activeGroup),
                  icon: GlyphIcon(
                    FrostedGlyphs.delete,
                    size: 15,
                    color: scheme.error,
                  ),
                  label: Text(
                    '删组',
                    style: TextStyle(color: scheme.error),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          if (stickers.isEmpty)
            FrostedCard(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 28),
              child: Column(
                children: [
                  Text(
                    groups.isEmpty ? '还没有自定义表情包' : '「$activeGroup」里还没有图片',
                    style: AppTextStyle.headline.of(context),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '从相册导入后，可在回帖、发帖与私信的表情面板直接点击发送。',
                    textAlign: TextAlign.center,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () => unawaited(_importImages(activeGroup)),
                    icon: const GlyphIcon(FrostedGlyphs.add, size: 16),
                    label: const Text('导入图片表情'),
                  ),
                ],
              ),
            )
          else
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: stickers.length,
              itemBuilder: (context, idx) {
                final item = stickers[idx];
                return PressScale(
                  scale: 0.94,
                  child: GestureDetector(
                    onLongPress: () => unawaited(_deleteSticker(item)),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(
                        context.corner(AppCorner.sm),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Container(
                            color: SurfaceLevel.card.colorOf(scheme),
                            child: Image.file(
                              File(item.filePath),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Center(
                                child: Text(
                                  '缺失',
                                  style: AppTextStyle.caption2
                                      .of(context)
                                      .copyWith(color: scheme.onSurfaceVariant),
                                ),
                              ),
                            ),
                          ),
                          Positioned(
                            top: 4,
                            right: 4,
                            child: FrostedTapSurface(
                              onPressed: () => unawaited(_deleteSticker(item)),
                              radius: 12,
                              child: Container(
                                width: 22,
                                height: 22,
                                decoration: BoxDecoration(
                                  color: scheme.scrim.withValues(alpha: 0.55),
                                  shape: BoxShape.circle,
                                ),
                                child: const Center(
                                  child: Text(
                                    '×',
                                    style: TextStyle(
                                      color: Color(0xFFFFFFFF),
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      height: 1,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
