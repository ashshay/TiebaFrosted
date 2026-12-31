import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/html_text.dart';
import '../../data/models.dart';
import '../../data/native_channels.dart';
import '../widgets/common.dart';
import '../widgets/qr_code_view.dart';
import '../widgets/remote_image.dart';
import '../widgets/segmented_capsule.dart';

/// 分享长图专用绝对时间格式：`YYYY-MM-DD HH:mm`（#49）。
String formatShareCardTime(int timestampSeconds) {
  if (timestampSeconds <= 0) return '';
  final dt = DateTime.fromMillisecondsSinceEpoch(timestampSeconds * 1000);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${dt.year}-${two(dt.month)}-${two(dt.day)} '
      '${two(dt.hour)}:${two(dt.minute)}';
}

/// 主楼 / 评论楼层 MD Glass 风格分享长图生成页（`RepaintBoundary` 离屏 PNG）。
///
/// - 最多 9 图按显式行布局（`Row + Expanded + AspectRatio(1)`）排成九宫格（#42）；
/// - 底栏操作与胶囊按钮按比例分宽，避免固定宽度导致窄屏挤压（#43）；
/// - 评论楼层（`post.floor > 1`）采用「外层评论 + 内层原帖引用」，二维码与链接仍指向原帖（#48）；
/// - 时间戳统一使用 `YYYY-MM-DD HH:mm` 绝对时间（#49）。
class ShareCardPage extends StatefulWidget {
  const ShareCardPage({
    super.key,
    required this.thread,
    required this.post,
    this.originPost,
    this.topReply,
  });

  final TiebaThread thread;
  final TiebaPost post;

  /// 评论长图模式下引用的主楼原帖；为空时回退使用 [thread] 标题/作者/摘要。
  final TiebaPost? originPost;
  final TiebaPost? topReply;

  @override
  State<ShareCardPage> createState() => _ShareCardPageState();
}

class _ShareCardPageState extends State<ShareCardPage> {
  final GlobalKey _cardKey = GlobalKey();
  bool _darkCard = false;
  bool _includeImages = true;
  bool _includeTopReply = true;
  bool _showQr = true;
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
        name:
            'tiebafrosted_card_${widget.thread.effectiveId}_${widget.post.floor}.png',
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
        name:
            'tiebafrosted_card_${widget.thread.effectiveId}_${widget.post.floor}.png',
      );
      if (!ok && mounted) {
        showFrostedToast(
          context,
          '当前平台不支持直接分享图片，请点击「保存相册」后分享',
          level: BannerLevel.warning,
        );
      }
    } on Object catch (e) {
      if (mounted) {
        showFrostedToast(
          context,
          '分享失败：${cleanError(e)}',
          level: BannerLevel.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final isComment = widget.post.floor > 1;
    final images = _includeImages
        ? widget.post.content.whereType<RichImageNode>().take(9).toList()
        : const <RichImageNode>[];
    final bodyNodes = images.isNotEmpty
        ? widget.post.content.where((n) => n is! RichImageNode).toList()
        : widget.post.content;
    final bodyText = richTextToPlainText(bodyNodes).trim();
    final url = 'https://tieba.baidu.com/p/${widget.thread.effectiveId}';
    final timeText = formatShareCardTime(widget.post.time);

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
    final rawOriginNodes = widget.originPost?.content;
    final originBody = rawOriginNodes != null
        ? (() {
            final textOnly = richTextToPlainText(
              rawOriginNodes.where((n) => n is! RichImageNode).toList(),
            ).trim();
            if (textOnly.isNotEmpty) return textOnly;
            return rawOriginNodes.any((n) => n is RichImageNode)
                ? '[图片内容]'
                : '';
          })()
        : widget.thread.abstractText.trim();
    final originAuthor = widget.originPost?.author.displayName.isNotEmpty == true
        ? widget.originPost!.author.displayName
        : widget.thread.author.displayName;
    final originTime = formatShareCardTime(
      widget.originPost?.time ?? widget.thread.createTime,
    );

    final toggles = <Widget>[
      _TogglePill(
        label: '包含图片',
        active: _includeImages,
        onTap: () => setState(() => _includeImages = !_includeImages),
      ),
      if (!isComment && widget.topReply != null)
        _TogglePill(
          label: '附带神评',
          active: _includeTopReply,
          onTap: () => setState(() => _includeTopReply = !_includeTopReply),
        ),
      _TogglePill(
        label: '二维码',
        active: _showQr,
        onTap: () => setState(() => _showQr = !_showQr),
      ),
      _TogglePill(
        label: '显示链接',
        active: _showLink,
        onTap: () => setState(() => _showLink = !_showLink),
      ),
    ];

    return FrostedPage(
      title: isComment ? '评论图片分享' : '生成分享卡片',
      foot: FrostedGlassBar(
        isBottomBar: true,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            14,
            8,
            14,
            MediaQuery.paddingOf(context).bottom + 8,
          ),
          child: Row(
            key: const ValueKey('share-card-footer'),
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
                const SizedBox(height: 10),
                // 选项胶囊按比例均分一行宽度（#43），不再出现固定宽度或参差折行。
                Row(
                  key: const ValueKey('share-card-toggle-row'),
                  children: [
                    for (var i = 0; i < toggles.length; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      Expanded(child: toggles[i]),
                    ],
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
                        else if (isComment)
                          Text(
                            '${widget.post.floor}楼评论',
                            style: TextStyle(fontSize: 12, color: subFg),
                          ),
                      ],
                    ),
                    if (!isComment &&
                        widget.thread.displayTitle.isNotEmpty) ...[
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
                        if (timeText.isNotEmpty)
                          Text(
                            timeText,
                            key: const ValueKey('share-card-time'),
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
                      _ShareCardImageGrid(
                        images: images,
                        placeholder: fg.withValues(alpha: 0.06),
                      ),
                    ],
                    if (isComment) ...[
                      const SizedBox(height: 14),
                      _OriginThreadQuote(
                        key: const ValueKey('share-card-origin-quote'),
                        forumName: widget.thread.forumName,
                        title: widget.thread.displayTitle,
                        author: originAuthor,
                        body: originBody,
                        timeText: originTime,
                        fg: fg,
                        subFg: subFg,
                        border: border,
                        accent: scheme.primary,
                      ),
                    ] else if (_includeTopReply && widget.topReply != null) ...[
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
                              richTextToPlainText(
                                widget.topReply!.content,
                              ).trim(),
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
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'TiebaFrosted',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.primary,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                _showQr ? '扫描右侧二维码查看原帖' : '贴吧长图分享',
                                style: TextStyle(fontSize: 11, color: subFg),
                              ),
                              if (_showLink) ...[
                                const SizedBox(height: 3),
                                Text(
                                  url,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 10.5, color: subFg),
                                ),
                              ],
                            ],
                          ),
                        ),
                        if (_showQr) ...[
                          const SizedBox(width: 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: QrCodeView(
                              key: const ValueKey('share-card-qr'),
                              data: url,
                              size: 64,
                              foreground: const Color(0xFF141820),
                              background: const Color(0xFFFFFFFF),
                            ),
                          ),
                        ],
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

/// 评论长图内层「原帖引用」卡片（#48）。
class _OriginThreadQuote extends StatelessWidget {
  const _OriginThreadQuote({
    super.key,
    required this.forumName,
    required this.title,
    required this.author,
    required this.body,
    required this.timeText,
    required this.fg,
    required this.subFg,
    required this.border,
    required this.accent,
  });

  final String forumName;
  final String title;
  final String author;
  final String body;
  final String timeText;
  final Color fg;
  final Color subFg;
  final Color border;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: fg.withValues(alpha: 0.045),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  [
                    forumName.isNotEmpty ? '原帖 · $forumName吧' : '原帖',
                    if (author.isNotEmpty) author,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: accent,
                  ),
                ),
              ),
              if (timeText.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  timeText,
                  style: TextStyle(fontSize: 10.5, color: subFg),
                ),
              ],
            ],
          ),
          if (title.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ],
          if (body.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              body,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: subFg,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 显式九宫格行布局：`Row + Expanded + AspectRatio(1)`（#42）。
///
/// 不用 `GridView`，避免无界高度下测量异常或末行缺格错位。
class _ShareCardImageGrid extends StatelessWidget {
  const _ShareCardImageGrid({
    required this.images,
    required this.placeholder,
  });

  final List<RichImageNode> images;
  final Color placeholder;

  @override
  Widget build(BuildContext context) {
    if (images.length == 1) {
      return ClipRRect(
        key: const ValueKey('share-card-grid'),
        borderRadius: BorderRadius.circular(12),
        child: RemoteImage(
          url: images.first.url,
          width: double.infinity,
          height: 200,
          fit: BoxFit.cover,
        ),
      );
    }
    final columns = (images.length == 2 || images.length == 4) ? 2 : 3;
    final rows = <Widget>[];
    for (var start = 0; start < images.length; start += columns) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 6));
      rows.add(
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var col = 0; col < columns; col++) ...[
              if (col > 0) const SizedBox(width: 6),
              Expanded(
                child: start + col < images.length
                    ? AspectRatio(
                        aspectRatio: 1,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: ColoredBox(
                            color: placeholder,
                            child: RemoteImage(
                              url: images[start + col].url,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ],
        ),
      );
    }
    return Column(
      key: const ValueKey('share-card-grid'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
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
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Center(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1.of(context).copyWith(
              color: active ? scheme.onPrimary : scheme.onSurface,
              fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}
