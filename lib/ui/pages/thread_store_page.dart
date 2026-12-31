import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';

import '../../data/models.dart';
import '../../data/repo.dart';
import '../../data/settings.dart';
import '../routes.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/glyphs.dart';
import '../widgets/refresh.dart';
import '../widgets/remote_image.dart';

/// 我的收藏帖子列表页（支持搜索、按吧筛选、多选批量取消收藏、默认只看楼主开关）。
class ThreadStorePage extends StatefulWidget {
  const ThreadStorePage({super.key});

  @override
  State<ThreadStorePage> createState() => _ThreadStorePageState();
}

class _ThreadStorePageState extends State<ThreadStorePage> {
  final ScrollController _scroll = ScrollController();
  final TextEditingController _search = TextEditingController();
  List<ThreadStoreItem> _items = [];
  bool _hasMore = true;
  bool _loading = true;
  bool _loadingMore = false;
  bool _searching = false;
  String _keyword = '';
  String _selectedForum = '';
  bool _selecting = false;
  final Set<int> _selectedIds = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_load(refresh: true)),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  List<String> get _forums {
    final seen = <String>{};
    final out = <String>[];
    for (final item in _items) {
      final f = item.forumName.trim();
      if (f.isNotEmpty && seen.add(f)) out.add(f);
    }
    return out;
  }

  List<ThreadStoreItem> get _filteredItems {
    final q = _keyword.trim().toLowerCase();
    return [
      for (final item in _items)
        if ((_selectedForum.isEmpty ||
                item.forumName.trim() == _selectedForum) &&
            (q.isEmpty ||
                item.title.toLowerCase().contains(q) ||
                item.forumName.toLowerCase().contains(q) ||
                item.authorName.toLowerCase().contains(q)))
          item,
    ];
  }

  bool _loadMoreQueued = false;

  void _onScroll() {
    if (!_scroll.hasClients || _loadMoreQueued) return;
    if (_scroll.offset >= _scroll.position.maxScrollExtent - 300 &&
        _hasMore &&
        !_loading &&
        !_loadingMore) {
      _loadMoreQueued = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadMoreQueued = false;
        if (!mounted || !_hasMore || _loading || _loadingMore) return;
        unawaited(_load(refresh: false));
      });
    }
  }

  Future<void> _load({required bool refresh}) async {
    if (refresh) {
      setState(() {
        _loading = _items.isEmpty;
        _error = null;
      });
    } else {
      setState(() => _loadingMore = true);
    }
    try {
      final offset = refresh ? 0 : _items.length;
      final list = await context.read<TiebaRepo>().getThreadStore(
        pageSize: 20,
        offset: offset,
      );
      if (!mounted) return;
      setState(() {
        _items = refresh ? list : [..._items, ...list];
        _hasMore = list.length >= 20;
        _loading = false;
        _loadingMore = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = cleanError(e);
        _loading = false;
        _loadingMore = false;
      });
    }
  }

  Future<void> _remove(ThreadStoreItem item) async {
    final ok = await showFrostedConfirm(
      context,
      title: '取消收藏',
      message: '确定取消收藏「${item.title}」？',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    try {
      await context.read<TiebaRepo>().toggleThreadStore(
        threadId: item.threadId,
        collect: false,
      );
      if (!mounted) return;
      setState(() {
        _items.removeWhere((e) => e.threadId == item.threadId);
        _selectedIds.remove(item.threadId);
      });
      showFrostedToast(context, '已取消收藏');
    } on Object catch (e) {
      if (mounted) {
        showFrostedToast(context, cleanError(e), level: BannerLevel.error);
      }
    }
  }

  Future<void> _batchRemove() async {
    if (_selectedIds.isEmpty) return;
    final ids = _selectedIds.toList();
    final ok = await showFrostedConfirm(
      context,
      title: '批量取消收藏',
      message: '确定取消收藏选中的 ${ids.length} 篇帖子？',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final repo = context.read<TiebaRepo>();
    var done = 0;
    for (final tid in ids) {
      try {
        await repo.toggleThreadStore(threadId: tid, collect: false);
        done++;
        if (mounted) {
          setState(() {
            _items.removeWhere((e) => e.threadId == tid);
            _selectedIds.remove(tid);
          });
        }
      } on Object {
        // 单条失败继续其余条目
      }
    }
    if (!mounted) return;
    setState(() {
      _selecting = false;
      _selectedIds.clear();
    });
    showFrostedToast(context, '已取消收藏 $done / ${ids.length} 篇帖子');
  }

  Future<void> _showMoreMenu() async {
    final settings = context.read<FrostedSettings>();
    final picked = await showFrostedChoices<String>(
      context,
      title: '收藏夹选项',
      showActionIcons: true,
      choices: [
        FrostedChoice(
          value: 'toggle_lz',
          label: settings.storeDefaultSeeLz
              ? '关闭「进贴默认只看楼主」'
              : '开启「进贴默认只看楼主」',
          subtitle: '仅影响从收藏夹打开帖子时的初始状态',
        ),
        if (_items.isNotEmpty)
          const FrostedChoice(value: 'select', label: '多选管理'),
      ],
    );
    if (picked == null || !mounted) return;
    if (picked == 'toggle_lz') {
      final next = !settings.storeDefaultSeeLz;
      await settings.setStoreDefaultSeeLz(next);
      if (mounted) {
        showFrostedToast(
          context,
          next ? '已开启：收藏进贴默认只看楼主' : '已关闭：收藏进贴展示全部楼层',
        );
      }
    } else if (picked == 'select') {
      setState(() {
        _selecting = true;
        _selectedIds.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final storeDefaultSeeLz = context.select<FrostedSettings, bool>(
      (s) => s.storeDefaultSeeLz,
    );
    final visible = _filteredItems;
    final forums = _forums;

    return FrostedPage(
      title: _selecting ? '已选 ${_selectedIds.length} 项' : '我的收藏',
      titleWidget: _searching
          ? SearchField(
              controller: _search,
              autofocus: true,
              hintText: '搜索标题 / 贴吧 / 作者',
              onChanged: (v) => setState(() => _keyword = v),
              onSubmitted: () => setState(() => _keyword = _search.text),
            )
          : null,
      actions: _selecting
          ? [
              TextButton(
                onPressed: () => setState(() {
                  if (_selectedIds.length == visible.length) {
                    _selectedIds.clear();
                  } else {
                    _selectedIds
                      ..clear()
                      ..addAll(visible.map((e) => e.threadId));
                  }
                }),
                child: Text(
                  _selectedIds.length == visible.length ? '全不选' : '全选',
                ),
              ),
              TextButton(
                onPressed: () => setState(() {
                  _selecting = false;
                  _selectedIds.clear();
                }),
                child: const Text('取消'),
              ),
            ]
          : _searching
          ? [
              TextButton(
                onPressed: () {
                  _search.clear();
                  setState(() {
                    _searching = false;
                    _keyword = '';
                  });
                },
                child: const Text('取消'),
              ),
            ]
          : [
              if (_items.isNotEmpty)
                IconButton(
                  onPressed: () => setState(() => _searching = true),
                  tooltip: '搜索收藏',
                  icon: const GlyphIcon(FrostedGlyphs.search, size: 19),
                ),
              IconButton(
                onPressed: _showMoreMenu,
                tooltip: '更多选项',
                icon: const GlyphIcon(FrostedGlyphs.more, size: 20),
              ),
            ],
      foot: _selecting
          ? FrostedGlassBar(
              isBottomBar: true,
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  14,
                  8,
                  14,
                  MediaQuery.paddingOf(context).bottom + 8,
                ),
                child: FilledButton(
                  onPressed: _selectedIds.isEmpty ? null : _batchRemove,
                  child: Text('取消收藏（${_selectedIds.length}）'),
                ),
              ),
            )
          : null,
      body: FrostedRefresh(
        topInset: pageTopInset(context),
        onRefresh: () => _load(refresh: true),
        child: _loading && _items.isEmpty
            ? const FrostedLoading(label: '加载收藏中...')
            : _error != null && _items.isEmpty
                ? FrostedEmpty(
                    title: '加载失败',
                    message: _error,
                    icon: FrostedGlyphs.bookmark,
                    action: FilledButton(
                      onPressed: () => _load(refresh: true),
                      child: const Text('重试'),
                    ),
                  )
                : _items.isEmpty
                    ? const FrostedEmpty(
                        title: '还没有收藏的帖子',
                        icon: FrostedGlyphs.bookmark,
                      )
                    : CustomScrollView(
                        controller: _scroll,
                        slivers: [
                          if (forums.isNotEmpty)
                            SliverToBoxAdapter(
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  14,
                                  pageTopInset(context) + 6,
                                  14,
                                  6,
                                ),
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      _ForumChip(
                                        label: '全部 (${_items.length})',
                                        active: _selectedForum.isEmpty,
                                        onTap: () => setState(
                                          () => _selectedForum = '',
                                        ),
                                      ),
                                      for (final f in forums) ...[
                                        const SizedBox(width: 6),
                                        _ForumChip(
                                          label: '$f吧',
                                          active: _selectedForum == f,
                                          onTap: () => setState(
                                            () => _selectedForum =
                                                _selectedForum == f ? '' : f,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          if (visible.isEmpty)
                            const SliverFillRemaining(
                              hasScrollBody: false,
                              child: FrostedEmpty(
                                title: '没有匹配的收藏',
                                message: '换个关键词或贴吧筛选试试',
                                icon: FrostedGlyphs.search,
                              ),
                            )
                          else
                            SliverPadding(
                              padding: EdgeInsets.fromLTRB(
                                14,
                                forums.isNotEmpty ? 4 : pageTopInset(context) + 8,
                                14,
                                MediaQuery.paddingOf(context).bottom +
                                    (_selecting ? 84 : 24),
                              ),
                              sliver: SliverList.separated(
                                itemCount:
                                    visible.length + (_loadingMore ? 1 : 0),
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 8),
                                itemBuilder: (context, idx) {
                                  if (idx >= visible.length) {
                                    return const Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 16,
                                      ),
                                      child: FrostedLoading(),
                                    );
                                  }
                                  final item = visible[idx];
                                  final selected =
                                      _selectedIds.contains(item.threadId);
                                  return FrostedCard(
                                    onPressed: _selecting
                                        ? () => setState(() {
                                            if (selected) {
                                              _selectedIds.remove(
                                                item.threadId,
                                              );
                                            } else {
                                              _selectedIds.add(item.threadId);
                                            }
                                          })
                                        : item.isDeleted
                                        ? null
                                        : () => openThread(
                                            context,
                                            threadId: item.threadId,
                                            forumName: item.forumName,
                                            postId: item.markPid > 0
                                                ? item.markPid
                                                : null,
                                            initialTitle: item.title,
                                            fromStore: true,
                                            initialSeeLz: storeDefaultSeeLz,
                                          ),
                                    onLongPress: _selecting
                                        ? null
                                        : () => _remove(item),
                                    child: Row(
                                      children: [
                                        if (_selecting) ...[
                                          Container(
                                            width: 22,
                                            height: 22,
                                            alignment: Alignment.center,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: selected
                                                  ? scheme.primary
                                                  : const Color(0x00000000),
                                              border: Border.all(
                                                color: selected
                                                    ? scheme.primary
                                                    : scheme.outline,
                                                width: 1.5,
                                              ),
                                            ),
                                            child: selected
                                                ? Text(
                                                    '✓',
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      height: 1,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: scheme.onPrimary,
                                                    ),
                                                  )
                                                : null,
                                          ),
                                          const SizedBox(width: 10),
                                        ],
                                        Avatar(
                                          url: item.authorPortrait,
                                          size: 36,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                item.isDeleted
                                                    ? '（帖子已删除）'
                                                    : item.title,
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: AppTextStyle.subheadline
                                                    .of(context)
                                                    .copyWith(
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: item.isDeleted
                                                          ? scheme
                                                                .onSurfaceVariant
                                                          : scheme.onSurface,
                                                    ),
                                              ),
                                              const SizedBox(height: 3),
                                              Row(
                                                children: [
                                                  Flexible(
                                                    child: Text(
                                                      joinMeta([
                                                        if (item
                                                            .forumName
                                                            .isNotEmpty)
                                                          '${item.forumName}吧',
                                                        item.authorName,
                                                      ]),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: AppTextStyle
                                                          .caption1
                                                          .of(context)
                                                          .copyWith(
                                                            color: scheme
                                                                .onSurfaceVariant,
                                                          ),
                                                    ),
                                                  ),
                                                  if (item.count > 0) ...[
                                                    const SizedBox(width: 6),
                                                    FrostedTag(
                                                      label:
                                                          '更新 ${item.count}',
                                                    ),
                                                  ],
                                                  if (item.isDeleted) ...[
                                                    const SizedBox(width: 6),
                                                    FrostedTag(
                                                      label: '已失效',
                                                      color: scheme.error,
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ),
                        ],
                      ),
      ),
    );
  }
}

class _ForumChip extends StatelessWidget {
  const _ForumChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return FrostedTapSurface(
      onPressed: onTap,
      pill: true,
      fill: active ? scheme.primary : SurfaceLevel.card.colorOf(scheme),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        child: Text(
          label,
          style: AppTextStyle.caption1.of(context).copyWith(
            color: active ? scheme.onPrimary : scheme.onSurface,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }
}
