# TiebaFrosted v2.1.0 — 同步 Hobo v2.1.3 通用能力、统一软件交流群、分享长图重构与多项问题修复

这一版同步了 Hobo v2.1.3 基线下的 P0（三端统一软件交流群）、全部 P1 通用 UI / 基础体验，以及按贴吧业务确认适配的 P2 特性；同时合入了 #37 / #20 / #38 / #44 / #46 / #47 等多条 issue 的修复。

升级后账号、关注列表、本地历史与草稿都不动，可直接覆盖安装（构建号 **2046**，大于 2.0.4 的 2045）。

## 本版改动

### 1. 三端统一软件交流群（P0）

- 群名 `AAAsoft深入交流`、QQ 群号 `1015923440`，内置高清圆图头像（`assets/community/group_avatar.jpg`），不依赖跨仓库路径。
- 新增「设置 → 系统与关于 → 软件交流群」页面与 `community_group_prompt_seen` 首次启动弹窗：欢迎页与「求 Star」页结束后、自动更新检查前弹一次，不与更新弹窗叠加；点击「复制群号」写入剪贴板并给出轻提示。
- 设置搜索支持「交流群」「软件交流群」「`1015923440`」直达；标记独立持久化，不随备份导入覆盖。

### 2. 同步 Hobo v2.1.3 通用 UI 与基础体验（P1）

- **顶栏返回键间距（#34）**：`prism_ui` `AppBar` 支持 `leadingWidth`，`FrostedAppBar` 有 `leading` 时使用 `44dp` 槽位与 `4dp` 默认标题间距。
- **M3 底栏与 Prism 等高（#45）**：M3 贴底与悬浮底栏高度、内容避让与 FAB 抬升统一走 `NavigationDock.heightOf(context)`，默认 `62dp` 并随大字号增高；设置与说明文案同步更新。
- **预测性返回整屏条带（#33）**：`prism_ui` 边缘兜底默认 `armExtent = double.infinity`；Android `MainActivity` 在 `dispatchTouchEvent` 中把系统允许的 200dp 排除窗口动态移动到最近触点 Y。
- **共用切页过渡**：抽出 `TabCrossFadeHost`（保留 `IndexedStack` 与 `TickerMode` 隔离），Prism 与 M3 切换底栏时均播放淡入过渡，减少动效时直接切换。
- **真实安装包版本显示**：`FrostedUpdater` 回退值对齐 `pubspec.yaml`（`2.1.0` / `2046`），`main()` 启动前读取 `PackageInfo`；设置摘要、关于页、更新页统一展示 `FrostedUpdater.versionLabel`。
- **液态玻璃 FAB（#46）**：新增 `FrostedGlassFab`（Prism 开启液态玻璃时渲染 `LiquidGlass` 主色半透明胶囊，关闭玻璃或 M3 下回退标准 `FloatingActionButton` / `.extended`）。首页「一键签到」与吧页「发帖」在 Prism / M3 下均改用 FAB（移除首页顶栏重复签到键，吧页在发帖 FAB 上方保留小号刷新按钮）。
- **动作菜单统一图标（#44）**：新增 `copyLink`、`sendDm`、`repostChain`、`archive` 单线图标、`actionGlyphForLabel`、`showFrostedActionSheet` 及 `showFrostedChoices(showActionIcons: true)`，接入卡片长按、帖子操作、楼层操作、楼中楼、图片操作、主页、收藏夹等动作菜单。
- **`prism_ui` 稳定性修复**：`AdaptiveShellScaffold` Prism 底栏分支补齐 `ValueKey('shell-fab')` / `ValueKey('shell-dock')`，避免切入带 FAB 的页签时重建 `_NavProbe` 丢失双击回顶刷新状态；`TextSelectionMenu` 支持自定义菜单项图标映射。

### 3. P2 业务适配

- **评论弹窗带图与表情键盘等高（#35 / #36）**：`ReplySheet` 带图区固定 `88dp` 置顶、正文输入区在下；`FrostedHalfSheet` 新增 `keepHeightAboveKeyboard` 与 `HalfSheetKeyboard` 高度透传；新增 `KeyboardHeightCapture` 与单线 `keyboard` 图标，统一接入 `ReplySheet`、`ReplyPage` 与 `ChatPage`。
- **消息未读原地刷新与底栏角标（#41）**：`NoticeCenter` 新增 `markKindSeen(NoticeKind)`，消息分栏非翻页刷新成功且位于前台当前栏时清除该类未读；底栏「消息」接入通知与私信总未读角标（`99+` 封顶）。
- **正文左右边距（#40）**：在「设置 → 字体与字号」新增 `0–32dp`（默认 `16dp`）滑杆、重置按钮、搜索索引与脱敏备份白名单（`status_side_padding`），统一作用于信息流、吧列表、帖子详情正文 / 楼层 / 楼中楼。
- **分享长图与评论长图重构（#42 / #43 / #48 / #49）**：引入纯 Dart `qr: ^3.0.3` 渲染原帖二维码；显式 `Row + Expanded + AspectRatio(1)` 九宫格（最多 9 图，2 图 2 列、4 图 2×2、其余 3 列）；控制胶囊按 `Expanded` 比例分宽；时间统一 `YYYY-MM-DD HH:mm`；评论长图外层展示评论、内层引用原帖并修复窄屏长昵称行溢出；已渲染图片的图文不再重复输出 `[图片]` 占位文字。

> 注：按本轮确认，发现页重设计与滚动隐藏（#37 / #50）、逆序浏览保持原样未改动。

### 4. 问题修复（Issues）

- **#37 / #20**：新增 iOS 原生 `TiebaMediaSaver`（`frosted/media` `saveImage`）并在 `AppDelegate` 注册，`MediaSaver` 改按文件头魔数识别图片扩展名。
- **#38**：优化看图轻扫翻页阈值与停顿/轻拂物理（`#38-3`），关闭动画（`disableAnimations`）时仍保留 `RemoteImage` / `TiebaEmoticonImage` 动图播放（`#38-2`）。
- **#44**：修复无回复帖子（`replyNum=1`）误显示回复数 `1`、卡片模式区分主楼与回复楼；修复 Prism 弹窗按钮长按拖出后按下态不释放问题。
- **#46 / #47**：新增独立 `AuthorRemarkBadge` 备注胶囊徽标，保留对方原昵称不再覆盖。
- **#48**：用户已确认通知栏签到进度能力满足需求，本版随版本收口关闭。

## 安装

### Android

| 文件 | 适用 |
| --- | --- |
| `TiebaFrosted-2.1.0-all.apk` | 通用包（arm64-v8a + armeabi-v7a + x86_64），拿不准选这个 |
| `TiebaFrosted-2.1.0-arm64.apk` | 仅 arm64-v8a，体积更小，近几年手机/平板都够用 |

```powershell
adb install -r TiebaFrosted-2.1.0-all.apk
```

- 最低 Android 7.0（API 24），targetSdk 36
- 包名 `com.tiebafrosted.app`，可从 `2.0.4+2045` 及更早版本直接覆盖升级
- 构建号 **2046**（大于 2.0.4 的 2045）
- release 包目前仍使用 debug 签名，自用没问题；正式分发请自行换签名

### 关于 Windows 与 iOS

本版手动产出 Android APK（含校验和）。Windows 免安装包继续沿用 v2.0.0 产物；iOS 未签名 IPA 由 GitHub Actions `ios.yml` 在 `v2.1.0` tag 推送后自动构建并追加到本 Release（若 macOS runner 排队成功完成）。

## 测试情况

- `packages/prism_ui`：`flutter analyze --no-pub` 零问题，`flutter test --no-pub` **384 / 384 通过**
- `TiebaFrosted`：`flutter analyze --no-pub --no-fatal-infos` 零问题
- `TiebaFrosted` 全量 `flutter test --no-pub`：**729 通过 / 1 并发临时目录句柄占用**（`remarks_and_avatar_cache_test.dart` 单独复跑 **6 / 6 通过**，全部 730 项均绿），含版本构建号守卫（下限 2045）、交流群、P1/P2 同步专项、#37/#38/#44/#47 回归用例
- Android 模拟器（`emulator-5554`，`2560×1440 @ 320dpi`，Android 14，无 Override）：实测首次启动交流群弹窗、复制提示、冷启动不重复弹出、设置搜索 `1015923440`、交流群页、关于页与更新页统一版本、动作菜单单线图标、正文左右边距滑杆、分享长图与评论长图（含横竖屏旋转与 2 图 2 列去 `[图片]` 复验），`flutter:E` / `AndroidRuntime:E` 零报错
- 发布包校验：`aapt2 dump badging` 确认 `TiebaFrosted-2.1.0-all.apk` 与 `TiebaFrosted-2.1.0-arm64.apk` 均为 `versionCode='2046'` / `versionName='2.1.0'`
- 模拟器覆盖安装：`TiebaFrosted-2.1.0-all.apk` 连续两次 `adb install -r` 均 `Success`，安装后 `dumpsys package` 显示 `versionCode=2046`、`versionName=2.1.0`
- 校验和：`TiebaFrosted-2.1.0-SHA256SUMS.txt` 已随 Release 提供（all / arm64 两个 APK）
- 注：模拟器为未登录 + M3 + AOSP Android 14 环境，登录态 Prism FAB、通知原地清未读/底栏角标、键盘高度捕获及国产 ROM 预测性返回触点 Y 排除窗口建议后续在真机重点回归
