import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';

import '../../data/image_cache.dart';
import '../../data/local_db.dart';
import '../../data/offline_service.dart';
import '../routes.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/glyphs.dart';

/// 本地离线缓存帖子管理页。
class OfflineThreadsPage extends StatefulWidget {
  const OfflineThreadsPage({super.key});

  @override
  State<OfflineThreadsPage> createState() => _OfflineThreadsPageState();
}

class _OfflineThreadsPageState extends State<OfflineThreadsPage> {
  List<OfflineThreadRecord> _items = [];
  int _totalBytes = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
  }

  Future<void> _load() async {
    final db = context.read<LocalDb>();
    final items = await db.getOfflineThreads();
    final bytes = await OfflineThreadService.totalMediaBytes();
    if (!mounted) return;
    setState(() {
      _items = items;
      _totalBytes = bytes;
      _loading = false;
    });
  }

  Future<void> _deleteOne(OfflineThreadRecord rec) async {
    final ok = await showFrostedConfirm(
      context,
      title: '删除离线缓存',
      message: '确定移除「${rec.title}」的本地缓存与图片？',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    await OfflineThreadService.deleteOfflineThread(
      context.read<LocalDb>(),
      rec.threadId,
    );
    if (mounted) {
      showFrostedToast(context, '已删除离线缓存');
      unawaited(_load());
    }
  }

  Future<void> _clearAll() async {
    final ok = await showFrostedConfirm(
      context,
      title: '清空全部离线缓存',
      message: '将移除所有已缓存的帖子与本地图片，是否继续？',
      destructive: true,
    );
    if (ok != true || !mounted) return;
    await OfflineThreadService.clearAllOfflineThreads(context.read<LocalDb>());
    if (mounted) {
      showFrostedToast(context, '已清空全部离线缓存');
      unawaited(_load());
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    return FrostedPage(
      title: '离线缓存',
      actions: [
        if (_items.isNotEmpty)
          TextButton(
            onPressed: _clearAll,
            child: const Text('清空'),
          ),
      ],
      body: _loading
          ? const FrostedLoading()
          : _items.isEmpty
          ? const FrostedEmpty(
              title: '暂无离线缓存',
              message: '在帖子页右上「更多」中选择「离线缓存本帖」，断网也能随时回看',
              icon: FrostedGlyphs.download,
            )
          : ListView.separated(
              padding: EdgeInsets.fromLTRB(
                14,
                pageTopInset(context) + 8,
                14,
                MediaQuery.paddingOf(context).bottom + 24,
              ),
              itemCount: _items.length + 1,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, idx) {
                if (idx == 0) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      '共 ${_items.length} 篇离线帖子 · 图片占用 ${formatBytes(_totalBytes)}',
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                  );
                }
                final rec = _items[idx - 1];
                return FrostedCard(
                  onPressed: () => openThread(
                    context,
                    threadId: rec.threadId,
                    forumId: rec.forumId,
                    forumName: rec.forumName,
                    initialTitle: rec.title,
                  ),
                  onLongPress: () => _deleteOne(rec),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rec.title.isNotEmpty ? rec.title : '帖子 #${rec.threadId}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.subheadline
                            .of(context)
                            .copyWith(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        joinMeta([
                          if (rec.forumName.isNotEmpty) '${rec.forumName}吧',
                          rec.authorName,
                          '${rec.postCount} 楼',
                          if (rec.mediaBytes > 0) formatBytes(rec.mediaBytes),
                          if (rec.savedAt > 0)
                            formatTiebaTime(rec.savedAt ~/ 1000),
                        ]),
                        style: AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
