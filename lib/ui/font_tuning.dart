import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';

import '../data/font_scale.dart';
import '../data/settings.dart';

/// 把分类排版设置与全局阅读行距接到文字上：字号按倍数缩放，行距按全局×分类生效，字重按档位覆盖。
extension FrostedFontTuning on BuildContext {
  /// 只在该分类的配置变化时重建调用方，拖动别的分类不会牵动整页。
  FontTuning fontTuningOf(FontCategory category) =>
      select<FrostedSettings, FontTuning>(
        (settings) => settings.tuningOf(category),
      );

  /// 订阅全局阅读行距倍率（1.0 为默认）。
  double lineHeightScaleOf() => select<FrostedSettings, double>(
    (settings) => settings.lineHeightScale,
  );

  TextStyle tuneText(
    AppTextStyle base,
    FontCategory category, {
    bool emphasized = false,
  }) {
    final style = base.of(this, emphasized: emphasized);
    final tuning = fontTuningOf(category);
    final globalLineHeight = category.supportsLineHeight
        ? lineHeightScaleOf()
        : 1.0;
    final combinedLineHeight = category.supportsLineHeight
        ? (globalLineHeight * tuning.lineHeight)
        : 1.0;
    final hasLineHeight = (combinedLineHeight - 1.0).abs() >= 0.001;
    if (tuning.isNeutral && !hasLineHeight) return style;
    return style.copyWith(
      fontSize: style.fontSize == null ? null : style.fontSize! * tuning.scale,
      fontWeight: tuning.weight.weight ?? style.fontWeight,
      height: hasLineHeight
          ? ((style.height ?? 1.42) * combinedLineHeight).clamp(1.0, 2.6)
          : style.height,
    );
  }
}
