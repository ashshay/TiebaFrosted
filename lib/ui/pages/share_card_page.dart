import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';

import '../../core/html_text.dart';
import '../../data/media_saver.dart';
import '../../data/models.dart';
import '../../data/native_channels.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/remote_image.dart';
import '../widgets/segmented_capsule.dart';

/// 主楼 / 神评 MD Glass 风格分享长图卡片生成页（`RepaintBoundary` 离屏 PNG）。
class ShareCardPage extends StatefulWidget {
  const ShareCardPage({
    super.key,
    required this.thread,
    required this.post,
    this.topReply,
  });

  final TiebaThread thread;
  final TiebaPost post;
  final TiebaPost? topReply;

  @override
  State<ShareCardPage> createState() => _ShareCardPageState();
}

class _ShareCardPageState extends State<ShareCardPage> {
  final GlobalKey _cardKey = GlobalKey();
  bool _darkCard = false;
  bool _includeImages = true;
  bool _includeTopReply = true;
  bool _showLink = true;
  bool _busy = false;

  Future<Uint8List?> _renderPng() async {
    final boundary = _cardKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) return null;
    final image = await boundary.toImage(pixelRatio: 3.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }

  Future<void> _saveToGallery() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final png = await _renderPng();
      if (png == null || png.isEmpty) {
        throw StateError('长图渲染失败');
      }
      await NativeChannels.saveImage(
        png,
        name: 'tiebafrosted_card_${widget.thread.effectiveId}_${widget.post.floor}.png',
      );
      if (mounted) showFrostedToast(context, '分享卡片已保存到相册');
    } on Object catch (e) {
      if (mounted) {
        showFrostedToast(context, cleanError(e), level: BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sharePng() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final png = await _renderPng();
      if (png == null || png.isEmpty) throw StateError('长图渲染失败');
      final ok = await NativeChannels.shareImage(
        png,
        name: 'tiebafrosted_card_${widget.thread.effectiveId}_${widget.post.floor}.png',
      );
      if (!ok && mounted) {
        // 桌面或未实现分享时退回保存相册或提示
        await context.read<MediaSaver>().saveImageFromUrl('');
      }
    } on Object catch (e) {
      if (mounted) {
        showFrostedToast(context, '分享失败：${cleanError(e)}', level: BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final isMain = widget.post.floor <= 1;
    final images = _includeImages
        ? widget.post.content.whereType<RichImageNode>().take(3).toList()
        : const <RichImageNode>[];
    final bodyText = richTextToPlainText(widget.post.content).trim();
    final url = 'https://tieba.baidu.com/p/${widget.thread.effectiveId}';

    final cardBg = _darkCard
        ? const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF151923), Color(0xFF0E1118)],
          )
        : const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF6F8FC), Color(0xFFEAF0FA)],
          );
    final glassFill = _darkCard
        ? const Color(0xCC1E2433)
        : const Color(0xE6FFFFFF);
    final fg = _darkCard ? const Color(0xFFF5F7FB) : const Color(0xFF141820);
    final subFg = _darkCard ? const Color(0xFFA8B3C7) : const Color(0xFF5D6778);
    final border = _darkCard
        ? const Color(0x28FFFFFF)
        : const Color(0x18141820);

    return FrostedPage(
      title: '生成分享卡片',
      foot: FrostedBlurBar(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            14,
            8,
            14,
            MediaQuery.paddingOf(context).bottom + 8,
          ),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : _saveToGallery,
                  child: Text(_busy ? '处理中...' : '保存相册'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: _busy ? null : _sharePng,
                  child: const Text('分享长图'),
                ),
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          14,
          pageTopInset(context) + 8,
          14,
          MediaQuery.paddingOf(context).bottom + 84,
        ),
        children: [
          FrostedCard(
            child: Column(
              children: [
                FrostedSegmentedControl<bool>(
                  value: _darkCard,
                  onChanged: (v) => setState(() => _darkCard = v),
                  segments: const [(false, '浅色玻璃'), (true, '深色玻璃')],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _TogglePill(
                      label: '包含图片',
                      active: _includeImages,
                      onTap: () =>
                          setState(() => _includeImages = !_includeImages),
                    ),
                    if (widget.topReply != null)
                      _TogglePill(
                        label: '附带神评',
                        active: _includeTopReply,
                        onTap: () => setState(
                          () => _includeTopReply = !_includeTopReply,
                        ),
                      ),
                    _TogglePill(
                      label: '显示链接',
                      active: _showLink,
                      onTap: () => setState(() => _showLink = !_showLink),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          RepaintBoundary(
            key: _cardKey,
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                gradient: cardBg,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: glassFill,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            widget.thread.forumName.isNotEmpty
                                ? '${widget.thread.forumName}吧'
                                : '百度贴吧',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (widget.post.isTopAgreePost)
                          Text(
                            '神评',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: scheme.error,
                            ),
                          )
                        else if (!isMain)
                          Text(
                            '${widget.post.floor}楼',
                            style: TextStyle(fontSize: 12, color: subFg),
                          ),
                      ],
                    ),
                    if (widget.thread.displayTitle.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        widget.thread.displayTitle,
                        style: TextStyle(
                          fontSize: 18,
                          height: 1.4,
                          fontWeight: FontWeight.w700,
                          color: fg,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Avatar(url: widget.post.author.portrait, size: 28),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            widget.post.author.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: fg,
                            ),
                          ),
                        ),
                        if (widget.post.time > 0)
                          Text(
                            formatTiebaTime(widget.post.time),
                            style: TextStyle(fontSize: 11, color: subFg),
                          ),
                      ],
                    ),
                    if (bodyText.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        bodyText,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.6,
                          color: fg,
                        ),
                      ),
                    ],
                    if (images.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      for (var i = 0; i < images.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: RemoteImage(
                            url: images[i].url,
                            width: double.infinity,
                            height: 180,
                            fit: BoxFit.cover,
                          ),
                        ),
                      ],
                    ],
                    if (_includeTopReply && widget.topReply != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: fg.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '热评 · ${widget.topReply!.author.displayName}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: scheme.primary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              richTextToPlainText(widget.topReply!.content)
                                  .trim(),
                              style: TextStyle(
                                fontSize: 13,
                                height: 1.5,
                                color: fg,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Container(height: 0.5, color: border),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Text(
                          'TiebaFrosted',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (_showLink)
                          Expanded(
                            child: Text(
                              url,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.right,
                              style: TextStyle(fontSize: 11, color: subFg),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TogglePill extends StatelessWidget {
  const _TogglePill({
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
