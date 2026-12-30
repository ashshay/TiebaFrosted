import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';

import '../../data/store.dart';
import 'glyphs.dart';

/// 昵称展示的统一切口：设过备注就用备注，否则用接口给的昵称。
///
/// 保留以兼容旧调用与测试；界面展示请优先使用 [remarkOf] 配合
/// [AuthorRemarkBadge]，保留对方原昵称并用独立徽标区分备注。
String remarkNameOf(BuildContext context, int uid, String fallback) {
  if (uid <= 0) return fallback;
  try {
    return context.select<FrostedStore, String>(
      (store) => store.nameFor(uid, fallback),
    );
  } on ProviderNotFoundException {
    // 组件单测经常只挂 Settings 不挂 Store：这时按原昵称显示即可，不把测试逼死。
    return fallback;
  }
}

/// 订阅单个 uid 的本地备注；没设过或上层未挂 [FrostedStore] 时返回空串。
///
/// `context.select` 只订阅「这个人」的备注，改别人的备注不会让整列表重建。
String remarkOf(BuildContext context, int uid) {
  if (uid <= 0) return '';
  try {
    return context.select<FrostedStore, String>(
      (store) => store.remarkFor(uid),
    );
  } on ProviderNotFoundException {
    return '';
  }
}

/// 独立备注徽标：原昵称始终原样保留，备注以圆角胶囊 + 图钉图标 +
/// `tertiary` 柔和色调紧随其后，避免与原昵称及「楼主 / 吧务 / Lv」矩形标签混淆。
class AuthorRemarkBadge extends StatelessWidget {
  const AuthorRemarkBadge({
    super.key,
    required this.remark,
    this.compact = false,
  });

  final String remark;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final text = remark.trim();
    if (text.isEmpty) return const SizedBox.shrink();
    final scheme = context.colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final fg = scheme.tertiary;
    final bg = fg.withValues(alpha: isDark ? 0.18 : 0.11);
    final border = fg.withValues(alpha: isDark ? 0.36 : 0.28);
    final baseStyle = AppTextStyle.caption2.of(context);
    return Semantics(
      label: '备注：$text',
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 5 : 6,
          vertical: compact ? 1 : 2,
        ),
        decoration: ShapeDecoration(
          color: bg,
          shape: AppShape.all(
            context.corner(AppCorner.full),
          ).copyWith(side: BorderSide(color: border, width: 0.7)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlyphIcon(FrostedGlyphs.pin, size: compact ? 9 : 10, color: fg),
            SizedBox(width: compact ? 2 : 3),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: baseStyle.copyWith(
                  color: fg,
                  fontSize: compact ? 10.5 : baseStyle.fontSize,
                  height: compact ? 1.15 : baseStyle.height,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 名字后面那枚小标记：提醒「这是你起的备注，不是对方昵称」。
class AuthorRemarkMark extends StatelessWidget {
  const AuthorRemarkMark({super.key, required this.color, this.size = 11});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 2),
      child: GlyphIcon(FrostedGlyphs.pin, size: size, color: color),
    );
  }
}
