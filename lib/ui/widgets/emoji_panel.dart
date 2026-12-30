import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';

import '../../core/emoticons.dart';
import '../../data/local_db.dart';
import '../../data/settings.dart';
import '../../data/sticker_store.dart';
import '../nav.dart';
import '../pages/sticker_manage_page.dart';
import 'common.dart';
import 'frosted_half_sheet.dart';
import 'press_scale.dart';
import 'remote_image.dart';

/// 记录最近一次真实键盘高度，供表情面板撑到与键盘等高。
///
/// 只接受更大的高度，避免键盘弹出 / 收起动画的中间值覆盖完整高度；
/// 切到表情面板、键盘收起后，最后一次高度仍会保留。
mixin KeyboardHeightCapture<T extends StatefulWidget> on State<T> {
  double _capturedKeyboardHeight = 0;

  /// 最近一次真实键盘高度（逻辑像素），尚未捕获到键盘时为 0。
  double get capturedKeyboardHeight => _capturedKeyboardHeight;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.maybeOf(context);
    final mediaKeyboard = media?.viewInsets.bottom ?? 0.0;
    // 半屏面板内部会被 removeViewInsets 去掉键盘高度，这里补读宿主透传值。
    final sheetKeyboard = HalfSheetKeyboard.of(context);
    final keyboard = math.max(mediaKeyboard, sheetKeyboard);
    if (keyboard > 0 && keyboard > _capturedKeyboardHeight) {
      _capturedKeyboardHeight = keyboard;
    }
  }

  /// 表情面板内容高度：与最近一次真实键盘等高；没有记录过键盘时用 [fallback]。
  ///
  /// [TiebaEmojiPanel] 的总高度为 `height + bottomPadding`，因此先减去
  /// [bottomPadding]，保证含底部安全区的总高度等于键盘高度，避免切换表情时上方跳动。
  double emojiPanelHeight(double fallback, double bottomPadding) {
    if (_capturedKeyboardHeight <= 0) return fallback;
    return math.max(0.0, _capturedKeyboardHeight - bottomPadding);
  }
}

/// 通用贴吧表情选择面板（回帖半屏面板、全屏发帖页、私信页共用）。
///
/// 顶部按使用频率展示「最近常用」，下方展示经典与扩展贴吧表情；
/// 传入 [onSelectSticker] 时底部展示分组切换条，支持切换自定义表情包与进入管理页。
class TiebaEmojiPanel extends StatefulWidget {
  const TiebaEmojiPanel({
    super.key,
    required this.onSelect,
    required this.height,
    this.onSelectSticker,
    this.backgroundColor,
    this.bottomPadding = 0,
  });

  final ValueChanged<TiebaEmoticon> onSelect;
  final ValueChanged<CustomStickerRecord>? onSelectSticker;
  final double height;
  final Color? backgroundColor;
  final double bottomPadding;

  @override
  State<TiebaEmojiPanel> createState() => _TiebaEmojiPanelState();
}

class _TiebaEmojiPanelState extends State<TiebaEmojiPanel> {
  String _activeTab = ''; // '' = 经典表情，其余为自定义分组名

  @override
  void initState() {
    super.initState();
    if (widget.onSelectSticker != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        StickerStore? stickers;
        try {
          stickers = context.read<StickerStore>();
        } on Object {
          stickers = null;
        }
        if (stickers != null && !stickers.loaded) {
          unawaited(stickers.load());
        }
      });
    }
  }

  void _openManage() {
    unawaited(pushPage(context, const StickerManagePage()));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    FrostedSettings? settings;
    try {
      settings = context.watch<FrostedSettings>();
    } on Object {
      settings = null;
    }

    StickerStore? stickerStore;
    if (widget.onSelectSticker != null) {
      try {
        stickerStore = context.watch<StickerStore>();
      } on Object {
        stickerStore = null;
      }
    }

    final customGroups = stickerStore?.groups ?? const <String>[];
    final activeGroup =
        _activeTab.isNotEmpty && customGroups.contains(_activeTab)
        ? _activeTab
        : '';

    final recentNames = settings?.recentEmoticons ?? const <String>[];
    final recents = <TiebaEmoticon>[
      for (final name in recentNames) ?TiebaEmoticons.byName(name),
    ];

    void handleTap(TiebaEmoticon emo) {
      if (settings != null) {
        unawaited(settings.recordRecentEmoticon(emo.name));
      }
      widget.onSelect(emo);
    }

    final showTabs = widget.onSelectSticker != null && stickerStore != null;

    return Container(
      height: widget.height + widget.bottomPadding,
      color: widget.backgroundColor ?? SurfaceLevel.card.colorOf(scheme),
      padding: EdgeInsets.fromLTRB(12, 8, 12, widget.bottomPadding + 6),
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (activeGroup.isNotEmpty && stickerStore != null) {
                  final list = stickerStore.stickersIn(activeGroup);
                  final columns = gridColumnsFor(
                    constraints.maxWidth,
                    minTile: 64,
                    max: 7,
                  );
                  if (list.isEmpty) {
                    return Center(
                      child: Text(
                        '该分组暂无表情',
                        style: AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                    );
                  }
                  return GridView.builder(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                    ),
                    itemCount: list.length,
                    itemBuilder: (context, idx) {
                      final sticker = list[idx];
                      return PressScale(
                        scale: 0.9,
                        child: FrostedTapSurface(
                          onPressed: () => widget.onSelectSticker?.call(sticker),
                          radius: context.corner(AppCorner.sm),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(
                              context.corner(AppCorner.sm),
                            ),
                            child: Image.file(
                              File(sticker.filePath),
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
                        ),
                      );
                    },
                  );
                }
                final columns = gridColumnsFor(
                  constraints.maxWidth,
                  minTile: 44,
                  max: 10,
                );
                return CustomScrollView(
                  slivers: [
                    if (recents.isNotEmpty) ...[
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            '最近常用',
                            style: AppTextStyle.caption2
                                .of(context)
                                .copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ),
                      SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          mainAxisSpacing: 6,
                          crossAxisSpacing: 6,
                        ),
                        itemCount: recents.length,
                        itemBuilder: (context, idx) => _EmojiTile(
                          emo: recents[idx],
                          onTap: () => handleTap(recents[idx]),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 10, bottom: 6),
                          child: Text(
                            '全部表情',
                            style: AppTextStyle.caption2
                                .of(context)
                                .copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ),
                    ],
                    SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisSpacing: 6,
                        crossAxisSpacing: 6,
                      ),
                      itemCount: TiebaEmoticons.all.length,
                      itemBuilder: (context, idx) => _EmojiTile(
                        emo: TiebaEmoticons.all[idx],
                        onTap: () => handleTap(TiebaEmoticons.all[idx]),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          if (showTabs) ...[
            const SizedBox(height: 6),
            SizedBox(
              height: 28,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _TabChip(
                    label: '经典',
                    selected: activeGroup.isEmpty,
                    onTap: () => setState(() => _activeTab = ''),
                  ),
                  for (final group in customGroups) ...[
                    const SizedBox(width: 6),
                    _TabChip(
                      label: group,
                      selected: activeGroup == group,
                      onTap: () => setState(() => _activeTab = group),
                    ),
                  ],
                  const SizedBox(width: 6),
                  _TabChip(
                    label: '+ 管理',
                    selected: false,
                    onTap: _openManage,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _TabChip extends StatelessWidget {
  const _TabChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return FrostedTapSurface(
      onPressed: onTap,
      radius: 14,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected
              ? scheme.primaryContainer
              : context.surfaceLevel.next.colorOf(scheme),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          label,
          style: AppTextStyle.caption2.of(context).copyWith(
            color: selected
                ? scheme.onPrimaryContainer
                : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _EmojiTile extends StatelessWidget {
  const _EmojiTile({required this.emo, required this.onTap});

  final TiebaEmoticon emo;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: emo.name,
      child: PressScale(
        scale: 0.88,
        child: FrostedTapSurface(
          onPressed: onTap,
          radius: context.corner(AppCorner.sm),
          child: Center(
            child: RemoteImage(
              url: emo.imageUrl,
              width: 28,
              height: 28,
              cacheWidth: 160,
              fit: BoxFit.contain,
              transparentPlaceholder: true,
              fadeIn: false,
            ),
          ),
        ),
      ),
    );
  }
}
