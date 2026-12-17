import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;

/// iOS 上是否要走「保守绘制」。
///
/// 起因是「切到『我的』页闪退」：1.4.5 起这一页会做头像取色、在后台解码头像并
/// 回读 RGBA，再把光晕（多层径向渐变）套一层 `ImageFiltered` 模糊 + `ShaderMask`
/// 收边，资料卡则走 `GlassPanel` 的渐变描边（`MaskFilter.blur`）与超椭圆裁剪。
/// 这些绘制路径只有登录后的「我的」页会走到，同一份 Dart 代码在 Android / Windows
/// 上一直正常，只在 iOS 上崩——iOS 3.27 起就只能走 Impeller，而 Impeller 与 Skia
/// 的光栅化实现不同，这套组合在 iOS 上不可用。
///
/// 注意：`Info.plist` 里的 `FLTEnableImpeller = false` 在当时的 Flutter 版本里已经
/// **不再生效**（iOS 只支持 Impeller，没有 Skia 可退），所以 1.5.0 只关掉这个开关
/// 修不好闪退。真正起作用的只有这里的 Dart 侧兜底。
///
/// 现在的保守模式把登录后「我的」页上这几条非通用路径全部摘掉：
/// - 不挂头像取色光晕（`MeAura` 不构建，也不做解码 / `toByteData` 回读）；
/// - 资料卡不用 `GlassPanel` 的 `CustomPaint` 描边（没有 `MaskFilter.blur`）；
/// - 头像外圈不加 `BoxShadow` 柔光。
/// 只保留普通容器、圆角矩形、纯色 / 普通渐变与图片这些所有页面都在用的绘制。
///
/// 桌面与 Android 保持原样。确认 iOS 稳定后再逐步把视觉加回来。
bool get frostedSafeRendering =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

/// 仅排查分支使用的单路径恢复开关；默认全部保守。
///
/// 诊断分支把 `defaultValue` 各自改成 `aura` / `glass` / `palette` / `shadow`，
/// 每次只把「我的」页的一条 1.4.5 绘制路径放回去，用来定位闪退根因。
/// 正式版本保持默认空串（全部保守）。
const String iosMeRestore = String.fromEnvironment(
  'IOS_ME_RESTORE',
  defaultValue: 'glassshadow',
);
bool get iosRestoreAura => iosMeRestore == 'aura';
bool get iosRestoreGlass => iosMeRestore == 'glass';
bool get iosRestoreAvatarPalette => iosMeRestore == 'palette';
bool get iosRestoreAvatarShadow => iosMeRestore == 'shadow';
bool get iosRestoreGlassShadow => iosMeRestore == 'glassshadow';
