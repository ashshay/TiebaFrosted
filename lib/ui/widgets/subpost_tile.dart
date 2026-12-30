import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';

import '../../core/html_text.dart';
import '../../data/font_scale.dart';
import '../../data/models.dart';
import '../../data/settings.dart';
import '../font_tuning.dart';
import '../theme.dart';
import 'author_remark.dart';
import 'common.dart';
import 'glyphs.dart';
import 'press_scale.dart';
import 'remote_image.dart';
import 'rich_text.dart';

/// 楼中楼单条回复项。排版跟随「评论区样式」：卡片或融合。
class SubPostTile extends StatelessWidget {
  const SubPostTile({
    super.key,
    required this.subPost,
    this.lzUserId = 0,
    this.commentStyle,
    this.showUsername,
    this.hideIpAddress,
    this.onAuthorTap,
    this.onReplyTap,
    this.onLongPress,
    this.onAgreeTap,
    this.onDisagreeTap,
    this.onLinkTap,
    this.onAtTap,
    this.onImageTap,
  });

  final TiebaSubPost subPost;
  final int lzUserId;
  final CommentStyle? commentStyle;
  final bool? showUsername;
  final bool? hideIpAddress;
  final VoidCallback? onAuthorTap;
  final VoidCallback? onReplyTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onAgreeTap;
  final VoidCallback? onDisagreeTap;
  final void Function(String url)? onLinkTap;
  final void Function(int uid, String name)? onAtTap;
  final void Function(List<RichImageNode> images, int index)? onImageTap;

  bool get _isLz => lzUserId > 0 && subPost.author.id == lzUserId;

  @override
  Widget build(BuildContext context) {
    final CommentStyle style;
    final bool showUser;
    final bool hideIp;
    if (commentStyle != null && showUsername != null && hideIpAddress != null) {
      style = commentStyle!;
      showUser = showUsername!;
      hideIp = hideIpAddress!;
    } else {
      final slice = context
          .select<
            FrostedSettings,
            ({CommentStyle commentStyle, bool showUsername, bool hideIpAddress})
          >(
            (s) => (
              commentStyle: s.commentStyle,
              showUsername: s.showBothUsernameAndNickname,
              hideIpAddress: s.hideIpAddress,
            ),
          );
      style = commentStyle ?? slice.commentStyle;
      showUser = showUsername ?? slice.showUsername;
      hideIp = hideIpAddress ?? slice.hideIpAddress;
    }
    if (style == CommentStyle.merged) {
      return _buildMerged(context, showUsername: showUser, hideIpAddress: hideIp);
    }
    return _buildCard(context, showUsername: showUser, hideIpAddress: hideIp);
  }

  Widget _buildCard(
    BuildContext context, {
    required bool showUsername,
    required bool hideIpAddress,
  }) {
    final scheme = context.colorScheme;
    final authorName = subPost.author.displayName;
    final authorRemark = remarkOf(context, subPost.author.id);
    final meta = joinMeta([
      if (showUsername) subPost.author.atUserName,
      if (subPost.time > 0) formatTiebaTime(subPost.time),
      if (!hideIpAddress && subPost.author.ipAddress.isNotEmpty)
        subPost.author.ipAddress,
    ]);

    return FrostedCard(
      fill: monetSubPostSurface(scheme, context.surfaceLevel.next, isM3: context.isM3),
      onPressed: onReplyTap,
      onLongPress: onLongPress,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: onAuthorTap,
            child: Avatar(url: subPost.author.portrait, size: 32),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      flex: 2,
                      child: GestureDetector(
                        onTap: onAuthorTap,
                        child: Text(
                          authorName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: context
                              .tuneText(
                                AppTextStyle.subheadline,
                                FontCategory.author,
                                emphasized: true,
                              )
                              .copyWith(color: scheme.onSurface),
                        ),
                      ),
                    ),
                    if (authorRemark.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Flexible(child: AuthorRemarkBadge(remark: authorRemark)),
                    ],
                    if (_isLz) ...[
                      const SizedBox(width: 6),
                      const FrostedTag(label: '楼主'),
                    ],
                    if (subPost.author.levelId > 0) ...[
                      const SizedBox(width: 6),
                      FrostedTag(
                        label: 'Lv.${subPost.author.levelId}',
                        color: scheme.onSurfaceVariant,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                TiebaRichContent(
                  nodes: subPost.content,
                  style: context
                      .tuneText(AppTextStyle.subheadline, FontCategory.subpost)
                      .copyWith(color: scheme.onSurface),
                  onLinkTap: onLinkTap,
                  onAtTap: onAtTap,
                  onImageTap: onImageTap,
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      meta,
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: scheme.onSurfaceVariant),
                    ),
                    const Spacer(),
                    if (onDisagreeTap != null)
                      PressScale(
                        scale: 0.94,
                        child: FrostedTapSurface(
                          onPressed: () {
                            Haptics.lightImpact();
                            onDisagreeTap!();
                          },
                          pill: true,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 4,
                            ),
                            child: GlyphIcon(
                              FrostedGlyphs.dislike,
                              size: 14,
                              color: subPost.agree.isDisagreed
                                  ? scheme.primary
                                  : scheme.onSurfaceVariant,
                              fill: subPost.agree.isDisagreed ? 1 : 0,
                            ),
                          ),
                        ),
                      ),
                    if (onAgreeTap != null)
                      PressScale(
                        scale: 0.94,
                        child: FrostedTapSurface(
                          onPressed: () {
                            Haptics.lightImpact();
                            onAgreeTap!();
                          },
                          pill: true,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            child: _buildAgreeGlyph(context, scheme, size: 14),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 融合样式：与楼层一致，去掉卡片底，时间·发帖地与点赞同排。
  Widget _buildMerged(
    BuildContext context, {
    required bool showUsername,
    required bool hideIpAddress,
  }) {
    final scheme = context.colorScheme;
    final authorName = subPost.author.displayName;
    final authorRemark = remarkOf(context, subPost.author.id);
    final meta = joinMeta([
      if (showUsername) subPost.author.atUserName,
      if (subPost.time > 0) formatTiebaDay(subPost.time),
      if (!hideIpAddress && subPost.author.ipAddress.isNotEmpty)
        subPost.author.ipAddress,
    ]);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onReplyTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            GestureDetector(
              onTap: onAuthorTap,
              child: Avatar(url: subPost.author.portrait, size: 32),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        flex: 2,
                        child: GestureDetector(
                          onTap: onAuthorTap,
                          child: Text(
                            authorName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context
                                .tuneText(
                                  AppTextStyle.subheadline,
                                  FontCategory.author,
                                  emphasized: true,
                                )
                                .copyWith(color: scheme.onSurface),
                          ),
                        ),
                      ),
                      if (authorRemark.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Flexible(
                          child: AuthorRemarkBadge(remark: authorRemark),
                        ),
                      ],
                      if (_isLz) ...[
                        const SizedBox(width: 6),
                        const FrostedTag(label: '楼主'),
                      ],
                    ],
                  ),
                  const SizedBox(height: 5),
                  TiebaRichContent(
                    nodes: subPost.content,
                    style: context
                        .tuneText(
                          AppTextStyle.subheadline,
                          FontCategory.subpost,
                        )
                        .copyWith(color: scheme.onSurface),
                    onLinkTap: onLinkTap,
                    onAtTap: onAtTap,
                    onImageTap: onImageTap,
                  ),
                  if (meta.isNotEmpty || onAgreeTap != null) ...[
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        if (meta.isNotEmpty)
                          Expanded(
                            child: Text(
                              meta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTextStyle.caption1
                                  .of(context)
                                  .copyWith(color: scheme.onSurfaceVariant),
                            ),
                          )
                        else
                          const Spacer(),
                        if (onDisagreeTap != null)
                          PressScale(
                            scale: 0.94,
                            child: FrostedTapSurface(
                              onPressed: () {
                                Haptics.lightImpact();
                                onDisagreeTap!();
                              },
                              pill: true,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                child: GlyphIcon(
                                  FrostedGlyphs.dislike,
                                  size: 14,
                                  color: subPost.agree.isDisagreed
                                      ? scheme.primary
                                      : scheme.onSurfaceVariant,
                                  fill: subPost.agree.isDisagreed ? 1 : 0,
                                ),
                              ),
                            ),
                          ),
                        if (onAgreeTap != null)
                          PressScale(
                            scale: 0.94,
                            child: FrostedTapSurface(
                              onPressed: () {
                                Haptics.lightImpact();
                                onAgreeTap!();
                              },
                              pill: true,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      '赞',
                                      style: AppTextStyle.caption1
                                          .of(context)
                                          .copyWith(
                                            color: subPost.agree.isAgreed
                                                ? scheme.error
                                                : scheme.onSurfaceVariant,
                                          ),
                                    ),
                                    if (subPost.agree.displayCount > 0) ...[
                                      const SizedBox(width: 4),
                                      CountRoll(
                                        text: formatCount(
                                          subPost.agree.displayCount,
                                        ),
                                        style: AppTextStyle.caption1
                                            .of(context)
                                            .copyWith(
                                              color: subPost.agree.isAgreed
                                                  ? scheme.error
                                                  : scheme.onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                    const SizedBox(width: 4),
                                    _buildAgreeGlyph(context, scheme, size: 15),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAgreeGlyph(
    BuildContext context,
    ColorScheme scheme, {
    required double size,
  }) {
    final color = subPost.agree.isAgreed
        ? scheme.error
        : scheme.onSurfaceVariant;
    if (context.disableAnimations) {
      return GlyphIcon(
        FrostedGlyphs.thumbUp,
        size: size,
        color: color,
        fill: subPost.agree.isAgreed ? 1 : 0,
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconTheme(
          data: IconThemeData(size: size, color: color),
          child: AnimatedGlyph(
            glyph: FrostedGlyphs.thumbUp,
            filled: subPost.agree.isAgreed,
          ),
        ),
        if (subPost.agree.displayCount > 0) ...[
          const SizedBox(width: 4),
          CountRoll(
            text: formatCount(subPost.agree.displayCount),
            style: AppTextStyle.caption1.of(context).copyWith(color: color),
          ),
        ],
      ],
    );
  }
}
