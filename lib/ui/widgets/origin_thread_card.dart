import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../../core/html_text.dart';
import '../../data/font_scale.dart';
import '../../data/models.dart';
import '../font_tuning.dart';
import '../theme.dart';
import 'common.dart';
import 'glyphs.dart';
import 'rich_text.dart';

/// 转发帖内嵌的原帖卡片（列表卡片与主楼详情共用）。
class OriginThreadCard extends StatelessWidget {
  const OriginThreadCard({
    super.key,
    required this.origin,
    this.hideMedia = false,
    this.compact = true,
    this.onTap,
    this.onImageTap,
  });

  final TiebaOriginThread origin;
  final bool hideMedia;
  final bool compact;
  final VoidCallback? onTap;
  final void Function(List<RichImageNode> images, int index)? onImageTap;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final innerLevel = context.surfaceLevel.next;
    final bg = innerLevel.colorOf(scheme);
    final radius = context.corner(AppCorner.md);

    if (origin.isDeleted) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: ShapeDecoration(
          color: bg,
          shape: RoundedSuperellipseBorder(
            borderRadius: BorderRadius.circular(radius),
            side: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.4),
              width: 0.5,
            ),
          ),
        ),
        child: Row(
          children: [
            GlyphIcon(
              FrostedGlyphs.info,
              size: 16,
              color: scheme.onSurfaceVariant,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '原帖已删除或不可见',
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      );
    }

    final title = origin.displayTitle;
    final preview = origin.previewText;
    final authorName = origin.author.displayName;
    final meta = joinMeta([
      if (origin.forumName.trim().isNotEmpty) '${origin.forumName.trim()}吧',
      if (origin.author.id > 0 ||
          origin.author.nameShow.isNotEmpty ||
          origin.author.name.isNotEmpty)
        authorName,
      if (origin.displayReplyNum > 0)
        '${formatCount(origin.displayReplyNum)} 回复',
    ]);

    return FrostedTapSurface(
      onPressed: origin.effectiveThreadId > 0 ? onTap : null,
      radius: radius,
      fill: bg,
      child: SurfaceScope(
        level: innerLevel,
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.all(compact ? 10 : 12),
          decoration: ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(radius),
              side: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.45),
                width: 0.5,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const FrostedTag(label: '原帖'),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTextStyle.caption1
                            .of(context)
                            .copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ],
                ],
              ),
              if (title.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  title,
                  maxLines: compact ? 2 : 3,
                  overflow: TextOverflow.ellipsis,
                  style: context
                      .tuneText(AppTextStyle.subheadline, FontCategory.title,
                          emphasized: true)
                      .copyWith(color: scheme.onSurface),
                ),
              ],
              if (preview.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  preview,
                  maxLines: compact ? 2 : 4,
                  overflow: TextOverflow.ellipsis,
                  style: context
                      .tuneText(AppTextStyle.footnote, FontCategory.body)
                      .copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
              if (!hideMedia && origin.images.isNotEmpty) ...[
                const SizedBox(height: 8),
                TiebaImageGrid(
                  images: origin.images,
                  maxDisplay: compact ? 3 : 6,
                  onTap: onImageTap == null
                      ? null
                      : (idx) => onImageTap!(origin.images, idx),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
