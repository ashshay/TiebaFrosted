# TiebaFrosted v2.1.1 — 带图发帖与动图修复、全账号一键签到保活、清除全部通知与 Prism 玻璃/视频/鸿蒙体验优化

这一版集中修复了带图发帖/回帖与动态信息流 `.jpg` 壳动图不动的问题，升级了全账号一键签到（即时反馈、通知栏逐吧进度与 Android 前台服务保活），在消息页新增「清除全部通知」按钮，并一并合入了 v2.1.0 以来积累的 Prism 液态玻璃补全、自定义背景图转场防叠影、鸿蒙/华为 WebView 与视频兼容、动态页刷新扩量及平板侧栏等优化。

升级后账号、关注列表、本地历史与草稿都不动，可直接覆盖安装（构建号 **2047**，大于 2.1.0 的 2046）。

## 本版改动

### 1. 图片上传与动图修复

- **修复带图片发帖/回帖失败**：
  - 对齐官方 `uploadPicture` 协议：`resourceId` 文件 MD5 改为大写、补齐 `cuid` / `cuid_galaxy2` / `cuid_gid` / `c3_aid` / `client_logid` 请求头、仅在吧名非空时传 `forum_name` / `small_flow_fname`、超时放宽至 60s，并补抓 `BAIDUID`。
  - 增加空文件与体积上限校验（普通图 5 MB / 原图 10 MB）、HTTP 413 明确提示、`data` 包裹兼容，以及 `originPic` 返回 0 宽高时回退到真实宽高。
  - `TiebaRepo.uploadImage` 统一接入 `_write` 登录态自检与 Cookie 自愈重试。
  - 新增 Android / iOS 原生上传前压缩（`frosted/media` `compressImage`）：保留 GIF 动图与未超限原图；非原图（或超 10 MB 原图）按 EXIF 校正方向后转 JPEG（必要时缩至 1080p 并逐档降质），上传结束后自动清理临时文件。
- **修复动态信息流与首楼动图不动**：
  - 线上实测贴吧 `frs/page`、`pb/page` 返回的 GIF 多为 `.jpg` 壳地址：`bigPic`/`dynamicPic` 带 `g%3D0` 返回静态 JPEG 首帧，`srcPic`/`bigCdnSrc` 为 `w%3D1920%3Bq%3D100` 且返回真实 `GIF89a`。
  - `pickImageUrl` 与 `matchAnimatedOrigin` 优先选中 `w=1920;q=100` 真动图变体并保留 `pic/item/...` 原图，同时避免把普通静态图（`srcPic` 为 `w=960;q=100`）误放大。
  - 已在模拟器实测公开动图帖与动图吧列表卡片均正常播放；旧快照缓存下拉刷新一次即可切换。

### 2. 全账号一键签到、即时反馈与前台保活

- **共享进度与即时反馈**：新增 `OkSignController` 统一首页 FAB、动态页顶栏图标与设置页的并发锁和进度；按下立即弹 Toast 提示，按钮切为进度环/转圈指示器，签到中再次点击可弹出实时进度窗（当前账号 `[x/y]`、贴吧名、状态与进度条）。
- **首页/动态页接入全账号签到**：新增「设置 → 自动签到 → 首页一键签到涵盖全部账号」开关；多账号时**长按**首页或动态页签到按钮随时可在「仅当前账号 / 全部账号」间切换。
- **多账号通知栏逐吧进度**：`okSignAllAccounts` 透传每个吧的 `current` / `total`，并修复 `OkSignNotifier` 切换账号且贴吧总数相同时单调去重吞帧的问题。
- **Android 前台保活服务**：新增 `OkSignForegroundService`（`foregroundServiceType="dataSync"`、`FOREGROUND_SERVICE_IMMEDIATE`），与 `OkSignNotifier` 共用同一渠道 `tieba_frosted_oksign` 与通知 ID `1089`，降低切后台被冻结或杀进程导致部分签到失效的概率；通道不可用或系统拒绝时自动回退普通进度通知。

### 3. 消息页「清除全部通知」按钮

- 在消息页非私信分栏（回复我 / 赞我 / @提到）且已登录时，顶栏右侧新增「清除全部通知」按钮。
- 二次确认后清空三栏已加载通知与本地快照（`TabSnapshotCache.clearNotifications`），并通过 `NoticeCenter.clearAll()` 将现有通知 ID 并入已读、清零未读角标及系统通知栏提醒（不影响服务器记录，下拉刷新可重拉，也不误清私信通知）。

### 4. Prism 液态玻璃、视频、鸿蒙兼容与体验优化

- **Issue #49 自定义背景图转场防叠影**：`CardPageRoute` 推入移动期间绘制背景层阻隔透字、落定后移除；M3 `SharedAxisPageRoute` 在自定义背景模式下执行先退后进不叠影。
- **Issue #51 Prism 液态玻璃补全**：抽出统一玻璃样式 `FrostedGlassPillSurface` 与 `FrostedFloatingTabBody`，让 FAB、底栏、半屏弹窗、分段胶囊与标签条全面跟随全局液态玻璃档位/模糊/清透预设联动。
- **视频与鸿蒙/华为兼容**：`InlineVideo` 默认暂停不提前创建播放器（点击画面播放/暂停不误触卡片，放大按钮直达沉浸全屏）；视频解析优先 HTTPS 且鸿蒙优先 `platformView`；WebView 在鸿蒙/华为设备上自动启用混合合成并补充加载错误提示（引导可改用粘贴 Cookie 登录）。
- **动态页刷新扩量**：推荐流 `page_thread_count` 提至 30 且刷新时并发拉取 3 批去重（部分失败仍返回成功数据）；关注流刷新连拉 2 页保留游标。
- **Issue #50 与杂项优化**：点击贴吧页右下角刷新按钮自动回顶；「底栏『我的』显示头像」开关迁至「布局与导航」；重排平板侧栏（主导航垂直居中、顶部快捷区与底部展开开关）；优化历史页、草稿箱、搜索页与用户发帖页悬浮分段布局。

## 安装

### Android

| 文件 | 适用 |
| --- | --- |
| `TiebaFrosted-2.1.1-all.apk` | 通用包（arm64-v8a + armeabi-v7a + x86_64），拿不准选这个 |
| `TiebaFrosted-2.1.1-arm64.apk` | 仅 arm64-v8a，体积更小，近几年手机/平板都够用 |

```powershell
adb install -r TiebaFrosted-2.1.1-all.apk
```

- 最低 Android 7.0（API 24），targetSdk 36
- 包名 `com.tiebafrosted.app`，可从 `2.1.0+2046` 及更早版本直接覆盖升级
- 构建号 **2047**（大于 2.1.0 的 2046）
- release 包目前仍使用 debug 签名，自用没问题；正式分发请自行换签名

### 关于 Windows 与 iOS

本版手动产出 Android APK（含校验和）。Windows 免安装包继续沿用 v2.0.0 产物；iOS 未签名 IPA 由 GitHub Actions `ios.yml` 在 `v2.1.1` tag 推送后自动构建并追加到本 Release。

## 测试情况

- `packages/prism_ui`：`flutter analyze --no-pub` 零问题，`flutter test --no-pub` **387 / 387 通过**
- `TiebaFrosted`：`flutter analyze --no-pub --no-fatal-infos` 零问题
- `TiebaFrosted` 全量 `flutter test --no-pub`：**756 通过 / 2 待复跑**，其中 `remarks_and_avatar_cache_test.dart` 单独复跑 **6 / 6 通过**（并发临时目录句柄占用），`dock_style_test.dart` 同步 Issue #51 `LiquidGlass` 断言后复跑全绿（合计 **758 / 758** 均通过）
- Android 模拟器（`emulator-5554`，`2560×1440 @ 320dpi`，Android 14，无 Override）：实测冷启动、动态推荐流、动图帖首楼与动图吧列表卡片双帧动图播放、自动签到设置页新增开关渲染与未登录态消息页，`AndroidRuntime:E` / `flutter:E` 零报错
- 发布包校验：`aapt2 dump badging` 确认 `TiebaFrosted-2.1.1-all.apk` 与 `TiebaFrosted-2.1.1-arm64.apk` 均为 `package='com.tiebafrosted.app'`、`versionCode='2047'` / `versionName='2.1.1'`
- 校验和：`TiebaFrosted-2.1.1-SHA256SUMS.txt` 已随 Release 提供（all / arm64 两个 APK）
- 注：发布前已用同一套代码在 `emulator-5554` 实测冷启动、动态流、动图帖与动图吧卡片双帧播放及自动签到设置页；打最终 `2047` 包时模拟器已断开，未再执行 `2047` 的 `adb install -r` 复验。模拟器当前为未登录环境，带图发帖/回帖、全账号一键签到与前台服务保活、消息页登录态「清除全部通知」按钮及鸿蒙设备兼容表现请登录后在真机回归。
