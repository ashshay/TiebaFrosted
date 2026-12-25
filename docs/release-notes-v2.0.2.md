# TiebaFrosted v2.0.2 — 右缘返回手势全面修复、动态页免进帖看全帖图、吧内与关注吧问题修复

这一版集中修复了一批影响日常浏览手感的返回手势与列表问题，并补齐了「在动态页未点进帖子也能顺序浏览整帖全部图片」的能力。

升级后账号、关注列表、本地历史与草稿都不动，可直接覆盖安装。

## 本版改动

### 1. 多场景右缘（预测性）返回手势被屏蔽修复（issue #42）

- **全屏看图页接入预测性返回**：看图路由 `_FrostedLightboxRoute` 混入 `PredictiveBackMotion`，跟手预览与提交收尾改为线性连续缩放淡出；边缘兜底激活时自动避让边缘 24dp 起手并在 `fallbackInProgress` 时取消翻页/缩放平移，不再抢跑吃掉右缘返回。
- **非预览态不再出现静默死区**：新增 `startUnclaimedFallback` / `endUnclaimedFallback`，当顶层处于 `PopScope(canPop: false)`（如求 Star 页、视频全屏、平板单页右栏）、入场/回弹动画尚未结束或无法跟手预览时，右缘左滑仍会正常触发返回回调。
- **平板与手感优化**：横向拖拽提交跨度上限封顶为 `240dp`（平板宽屏不再需要拖太远），统一横屏/小窗下边缘排除带纵向夹取逻辑与原生 `MainActivity.kt` 对齐，适当放宽右拇指轻度斜向弧线容差并保留靠边竖向滚动。
- **状态同步与手势互斥**：`PredictiveBackEdgeDetector.armed`、`settings.predictiveBack`、`reduceMotion`、非国产 ROM 探针与根级 `canHandlePop` 严格同频；拦截平板右栏内层 `NavigationNotification`，防止退回右栏首屏时误清空根级可返回态；视频进度拖拽、头像裁剪、动态/消息左右切页、`DragBackRouteMixin`、`PagedSheetRoute` 同步补齐互斥与接入。

### 2. 动态页未点入帖子时也能顺序浏览整帖图片（issue #28-2）

- 新增 `imageIdentityKeys` 与 `ThreadImageFeedPager`，通过贴吧图片文件主干与规范地址对不同 CDN / 缩放参数 / 扩展名（如 `.webp` 与 `.jpg`、`?tbpicau=...`）去重，打开卡片预览图后立即在后台按页拉取主楼剩余图与后续楼层图片，自动跳过纯文字页。
- `ImageViewerPage` 新增 `eagerLoadMore`，点开第 1 张即后台预拉并实时更新总张数与「保存全部」；新追加图片同步应用「默认加载原图」设置，停在末尾加载页且后续无新图时自动退回最后一张避免越界。
- 动态页三个分栏（推荐 / 关注 / 热榜）全部接入 `openThreadPreviewImages`；`TiebaRepo.getThreadPage` 新增 `recordHistory` 参数，未进帖仅看图时不写入浏览历史。

### 3. 其他重要修复

- **退出重进后顶栏 / 底栏缺失（issue #33）**：`FrostedShell` 的 `IndexedStack` 显式为每个分栏包裹带 `ValueKey` 的 `TickerMode(enabled: i == widget.index)`，修复 `IndexedStack` 不禁用 `TickerMode` 导致后台 `FeedPage` 在冷启动恢复续看锚点时误改共享 `ChromeController.hidden` 的问题；`HomePage`、`FeedPage`、`NotificationsPage` 统一加上 `TickerMode && Visibility` 守卫，`FeedPage` 自动刷新回顶的 `jumpTo(0)` 加上 `_restoringRecScroll` 保护，`ChromeScrollListener` 在列表不足一屏时自动帧后恢复栏位可见。
- **吧内「最新」分栏偶发只剩置顶帖（issue #36）**：`ForumPage` 在 `frs/page` 返回非置顶帖不足 6 条且 `thread_id_list` 仍有剩余 ID 时，立即自动补拉 `state.pending`（每批 30 条，最多 3 批）；同时增加 `loadGen` 请求代际保护，丢弃迟到的旧响应和旧异常。
- **首页已关注贴吧列表 200 个上限排查修复（issue #41）**：对照 `TiebaLite` 运行时接口 `ITiebaApi.allForumGuideFlow` 与 `Oolong` `LikeRemoteDataSource.forumGuide`，将 `/c/f/forum/forumGuide` 的 `call_from` 由 `'4'` 修正为 `'3'`，并将分页安全上限从 `20`（1000 个）提升到 `50`（2500 个），保留空页与无新增保护。

## 安装

### Android

| 文件 | 适用 |
| --- | --- |
| `TiebaFrosted-2.0.2-all.apk` | 通用包（arm64-v8a + armeabi-v7a + x86_64），拿不准选这个 |
| `TiebaFrosted-2.0.2-arm64.apk` | 仅 arm64-v8a，体积更小，近几年手机/平板都够用 |

```powershell
adb install -r TiebaFrosted-2.0.2-all.apk
```

- 最低 Android 7.0（API 24），targetSdk 36
- 包名 `com.tiebafrosted.app`，可从 `2.0.1+2042` 及更早版本直接覆盖升级
- 构建号 **2043**（大于 2.0.1 的 2042）
- 仍是 debug 签名，自用没问题；正式分发请自行换签名

### 关于 Windows 与 iOS

本版**只手动发布 Android**。Windows 免安装包继续沿用 v2.0.0 产物；iOS 未签名 IPA 由 tag 触发 GitHub Actions 自动构建（未经过 iOS 真机验证）。

## 已知说明

- **#41（>200 关注贴吧）**：本地没有 >200 关注贴吧的账号，已按 `TiebaLite` / `Oolong` 参数修正并通过多页单测验证；如在真实 >200 关注账号上仍停在 200，欢迎在 issue 下反馈。
- **#42（帖子预览图大小调整开关）**：本版已修右缘返回手势问题，预览图大小调节开关暂未纳入本版，可另开功能建议追踪。

## 测试情况

- `flutter analyze`（`TiebaFrosted` 与 `packages/prism_ui`）：无问题
- `packages/prism_ui` 测试：全绿
- `TiebaFrosted` 全量测试（`flutter test --concurrency=1`）：全绿（含新增右缘返回、动态免进帖看全帖图及 #33 / #36 / #41 回归用例）
- 模拟器实测（`2509FPN0BC` / `XIAOMI` / Android 14 / `x86_64`）：`PopScope(canPop: false)` 页、全屏看图页（`3 / 12` 不断翻页）、平板 1280dp 搜索页、吧主页斜向弧线右缘返回及历史页返回均正常并清空排除区；动态页 2 图卡片免进帖自动补拉到 `1 / 4` → `3 / 12` 且不污染浏览历史；冷启动后首页顶/底栏正常可见；`漫画交易吧`「最新」分栏同时正常显示置顶帖与最新帖；Release 包覆盖安装启动检查通过。
