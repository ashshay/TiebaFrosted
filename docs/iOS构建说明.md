# iOS 分支说明（构建与安装）

`ios` 分支 = `main` 的全部 Flutter/Dart 代码 + iOS 平台工程 + 一条 macOS Actions 流水线。
Android 目录与主分支保持一致，iOS 相关改动不影响 Android 产物。

## 目录

| 路径 | 说明 |
| --- | --- |
| `ios/` | Flutter iOS 平台工程（Runner、xcworkspace、xcassets、Swift 桥接） |
| `ios/Runner.xcodeproj` | `IPHONEOS_DEPLOYMENT_TARGET = 15.0`，插件走 Swift Package Manager（无 Podfile） |
| `ios/Runner/TiebaWebSession.swift` | `frosted/cookies` 通道：读 / 注入 / 清理贴吧 Cookie（WKWebView 共享 cookie store） |
| `ios/Runner/TiebaNativeHttp.swift` | `frosted/http` 通道：走系统 `URLSession` 执行 Dio/更新请求，与 WKWebView 共用代理与网络栈 |
| `.github/workflows/ios.yml` | macOS runner：`flutter build ios --release --no-codesign` → 打包未签名 IPA |

## 构建产物

流水线在每次推送到 `ios` 分支时运行，产物为 **未签名 IPA**：

```
TiebaFrosted-<版本>-unsigned.ipa
TiebaFrosted-<版本>-unsigned.ipa.sha256
```

下载位置：仓库 Actions → 对应 run → Artifacts → `TiebaFrosted-iOS-unsigned`。
推送 `v*` 标签时，IPA 会同时附加到对应的 GitHub Release。

## 本地 / 手动构建

需要 macOS + **Xcode 26 以上**（`video_player_avfoundation 2.12` 用了 iOS 26 SDK 的 Swift 6.2 接口，Xcode 16.4 编不过）+ Flutter 3.47.6：

```bash
flutter pub get
flutter build ios --release --no-codesign

mkdir -p Payload
cp -R build/ios/iphoneos/Runner.app Payload/Runner.app
zip -qry TiebaFrosted-unsigned.ipa Payload
```

## 安装

未签名包不能直接双击装进 iPhone，需要自己签名后再装：

- **Sideloadly / AltStore（Windows / macOS 均可）**：用 Apple ID 免费证书签名，7 天有效期，最多 3 个 App。
- **TrollStore**（支持的系统版本）：直接安装 IPA，无有效期限制。
- **开发者证书 + 描述文件**：`codesign -f -s "Apple Development: ..."` 后走 Xcode Devices 或 `ios-deploy`。

## 当前 iOS 侧实现范围

| 通道 | Android | iOS |
| --- | --- | --- |
| `frosted/cookies` | ✅ | ✅ `TiebaWebSession.swift` |
| `frosted/http`（原生网络栈） | —（直走 `dart:io`） | ✅ `TiebaNativeHttp.swift`（`URLSession`） |
| `frosted/media`（存图 / 存视频） | ✅ | 未实现，Dart 侧抛 `MissingPluginException` 后由调用方降级 |
| `frosted/browser` / `frosted/share` / `frosted/official` / `frosted/scheduler` | ✅ | 未实现，Dart 侧静默降级 |

也就是说：iOS 版目前能登录（网页登录抓 Cookie、粘贴 BDUSS 登录）、浏览、发帖回帖；
保存到相册、系统分享、跳官方贴吧、原生定时签到这几项在 iOS 上是降级状态，后续按需补 Swift 实现。

## 渲染：iOS 的 Impeller 不能关，改用 Dart 侧保守模式

> 更正（1.5.1 起）：1.5.0 在 `Info.plist` 里写的 `FLTEnableImpeller = false` **没有作用**。
> Flutter 在 2025-02-25 就停止读取这个键了，iOS 自 3.27 起只支持 Impeller，没有 Skia
> 可退（见 [Impeller 文档](https://docs.flutter.dev/perf/impeller)）。所以 1.5.0 实际
> 生效的只有下文的 Dart 兜底，闪退没有修好。1.5.1 已把这个无效键从 plist 删除。

「切到『我的』页闪退」只在登录后的 iOS 上出现，游客态和其它页面都正常。1.4.5 重做
「我的」页时，给登录态加了三条其它页面不走的绘制路径：

1. 头像取色（`AvatarPaletteCache`）：下载头像后用 `instantiateImageCodecWithSize`
   解码，再 `Image.toByteData(rawRgba)` 在 GPU 上回读像素、按色相分桶取主色；
2. `MeAura`：五层大半径径向渐变的自绘光晕，外层再套 `ImageFiltered` 模糊与
   `ShaderMask(dstIn)` 收边；
3. `GlassPanel`：半透明渐变底 + 带 `MaskFilter.blur` 的渐变描边（`GlassRimPainter`）
   + 超椭圆裁剪。

这些在 Android / Windows 上跑了几个版本都正常，只会在 iOS（唯一后端 Impeller）上崩。
公开问题里有过相近的 Impeller 崩溃记录，例如
[flutter#188019](https://github.com/flutter/flutter/issues/188019)（渐变 `drawRect` 在
`RenderPassMTL::SetPipeline` 崩溃）、
[flutter#130765](https://github.com/flutter/flutter/issues/130765)（saveLayer + blur）、
[flutter#180974](https://github.com/flutter/flutter/issues/180974)（`MaskFilter.blur`）。

`lib/ui/render_safety.dart` 的 `frostedSafeRendering` 在 iOS 上打开「保守模式」，把这三条
路径从登录后的「我的」页整条摘掉（只看平台，Android / Windows 视觉不变）：

- `MePage` 不构建 `MeAura`（光晕、`ImageFiltered`、`ShaderMask` 全部不出现），并跳过
  光晕几何测量；
- 不调用头像取色：`AvatarPaletteCache.colorFor` 直接返回 `null`，用主题强调色兜底；
- `GlassPanel` 退化成圆角矩形 + 半透明纯色 + 1px 细边，不再有 `CustomPaint` /
  `MaskFilter.blur` / 超椭圆 / `BoxShadow`；
- 头像外圈不加 `BoxShadow` 柔光。

保留的只有普通容器、圆角矩形、纯色/普通渐变和图片。测试包（1.5.1+2028）就是用来验证
这一版是否还闪退；稳定后再逐项加回视觉。
