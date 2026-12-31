import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';

import '../data/auto_sign_scheduler.dart';
import '../data/custom_images.dart';
import '../data/dock_tabs.dart';
import '../data/im_center.dart';
import '../data/native_channels.dart';
import '../data/notice_center.dart';
import '../data/oksign_controller.dart';
import '../data/oksign_notifier.dart';
import '../data/repo.dart';
import '../data/settings.dart';
import '../data/store.dart';
import '../data/updater.dart';
import 'chrome.dart';
import 'desktop_shortcuts.dart';
import 'dock_tab_ui.dart';
import 'pages/community_group_page.dart';
import 'pages/feed_page.dart';
import 'pages/home_page.dart';
import 'pages/me_page.dart';
import 'pages/notifications_page.dart';
import 'pages/onboarding_page.dart';
import 'pages/star_request_page.dart';
import 'routes.dart';
import 'widgets/common.dart';
import 'widgets/glyphs.dart';
import 'widgets/remote_image.dart';
import 'widgets/tab_transition.dart';

/// 应用主壳：四格页面（首页 / 动态 / 消息 / 我的）+ Prism 液态玻璃底栏。
///
/// 底栏有两种外观：悬浮药丸（默认）与贴底通栏，由「设置 → 底栏样式」切换；
/// 两者共用同一组格子与选中态，只换外壳。
///
/// 四格页面常驻 IndexedStack 保活（首次切换不触发重载），
/// 「首页」「动态」「消息」支持双击底栏图标回顶并手动刷新。
/// 四格的先后由「设置 → 底栏项目排序」决定，选中态按 [DockTab] 身份跟踪，
/// 因此重排后当前页不会跳到别的格子上；「设置 → 浏览与显示」可以整格收起
/// 「动态」入口，此时底栏只剩三格，动态信息流也不再构建。
class FrostedShell extends StatefulWidget {
  const FrostedShell({super.key});

  @override
  State<FrostedShell> createState() => _FrostedShellState();
}

class _FrostedShellState extends State<FrostedShell>
    with WidgetsBindingObserver {
  DockTab _currentTab = DockTab.home;

  /// 平板右栏：帖子详情这类页面进这里，而不是整页盖住左边列表。
  final DetailPaneController _detailPane = DetailPaneController();
  StreamSubscription<String>? _deepLinkSub;
  StreamSubscription<NoticeNotificationPayload>? _noticeTapSub;
  StreamSubscription<DesktopCommand>? _shortcutSub;
  NoticeCenter? _notices;
  ImCenter? _im;
  AutoSignScheduler? _autoSign;

  /// 2.0「求 Star」页：第二次进入时整页盖在主壳前，看过后永不再弹。
  ///
  /// 判定来自 [FrostedSettings.registerLaunch]（进程入口只算一次）；这里留一个
  /// 本地开关，好让用户点完按钮后当场收回，而不用等一次重建。
  bool _showStarAsk = false;
  bool _promptsScheduled = false;
  bool _autoUpdateTriggered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final settings = context.read<FrostedSettings>();
    _showStarAsk = settings.starAskDue;
    final tabs = settings.visibleDockTabs;
    final startTab = settings.startTab;
    _currentTab = tabs.isEmpty
        ? DockTab.home
        : tabs[startTab.clamp(0, tabs.length - 1)];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // 通知中心起来以后自己排定时拉取，新通知同时接入前台横幅与系统通知栏。
      final center = context.read<NoticeCenter>();
      _notices = center
        ..onHeadsUp = _onHeadsUp
        ..onSystemNotify = _onSystemNotify
        ..onClearSystemNotices = () => unawaited(noticeNotifier.cancel());
      center.bootstrap();

      // 本地私信中枢：恢复本地会话并在需要时维持长连接，新私信接入前台横幅。
      final im = context.read<ImCenter>();
      _im = im
        ..onIncomingMessages = _onIncomingDm
        ..onMiscNoticePush = () {
          if (mounted) unawaited(_notices?.refresh(announce: true));
        };
      unawaited(im.bootstrap());

      // 每日定时签到调度：同步 Android 原生闹钟并在前台兜底补签。
      _autoSign = AutoSignScheduler(
        repo: context.read<TiebaRepo>(),
        settings: context.read<FrostedSettings>(),
        store: context.read<FrostedStore>(),
        accentProvider: () => mounted ? context.colorScheme.primary : null,
        onCompleted: (_) {
          if (mounted) context.read<ChromeController>().requestHomeRefresh();
        },
      )..bootstrap();

      unawaited(_handleInitialNotificationLaunch());
      unawaited(_handleInitialDeepLink());
    });
    // 热启动点击系统通知栏跳转对应帖子或通知中心。
    _noticeTapSub = noticeNotifier.taps.listen((payload) {
      if (mounted) unawaited(_handleNoticePayload(payload));
    });
    // 冷启动走 initialLink，热启动走这条流；两者都交给同一个分发器。
    _deepLinkSub = NativeChannels.deepLinks().listen((link) {
      if (mounted) unawaited(openTiebaUrl(context, link));
    });
    // 桌面快捷键（Ctrl+R / Ctrl+1…4）：顶层只负责按键，动标签页还得主壳来。
    _shortcutSub = DesktopShortcutBus.instance.commands.listen(
      _onDesktopCommand,
    );
  }

  /// 桌面快捷键落地的部分：刷新当前标签页 / 按序号切标签。
  void _onDesktopCommand(DesktopCommand command) {
    if (!mounted) return;
    switch (command) {
      case DesktopCommand.refreshTab:
        final tabs = context.read<FrostedSettings>().visibleDockTabs;
        final position = tabs.indexOf(_currentTab);
        if (position >= 0) _onNavDoubleTap(position);
      case DesktopCommand.tab1:
        _selectTabAt(0);
      case DesktopCommand.tab2:
        _selectTabAt(1);
      case DesktopCommand.tab3:
        _selectTabAt(2);
      case DesktopCommand.tab4:
        _selectTabAt(3);
    }
  }

  void _selectTabAt(int index) {
    final tabs = context.read<FrostedSettings>().visibleDockTabs;
    if (index < 0 || index >= tabs.length) return;
    _onDockSelected(index);
  }

  /// 切到后台交给 Android JobScheduler；回到前台同步后台状态并补查通知与定时签到。
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    _notices?.setForeground(resumed);
    _im?.setForeground(resumed);
    if (resumed) {
      unawaited(_autoSign?.onResume());
    }
  }

  void _onSystemNotify(List<NoticeItem> fresh) {
    if (!mounted || fresh.isEmpty) return;
    unawaited(
      noticeNotifier.showNotices(
        fresh,
        accent: context.colorScheme.primary,
        requestPermission: false,
      ),
    );
  }

  Future<void> _handleInitialNotificationLaunch() async {
    final payload = await noticeNotifier.consumeLaunchPayload();
    if (payload != null && mounted) {
      await _handleNoticePayload(payload);
    }
  }

  Future<void> _handleNoticePayload(NoticeNotificationPayload payload) async {
    if (!mounted) return;
    if (payload.isPrivateMessage) {
      await (_im ?? context.read<ImCenter>()).reloadFromStorage();
      if (!mounted) return;
      await openPrivateChat(
        context,
        uid: payload.peerUid,
        nameShow: payload.title,
        portrait: payload.peerPortrait,
      );
      return;
    }
    final center = _notices ?? context.read<NoticeCenter>();
    await center.reloadFromStorage();
    if (!mounted) return;
    if (payload.noticeId.isNotEmpty) {
      center.markSeen(payload.noticeId);
    }
    if (payload.isThread) {
      await openThread(
        context,
        threadId: payload.threadId,
        forumName: payload.forumName,
        postId: payload.postId > 0 ? payload.postId : null,
        initialTitle: payload.title,
      );
      return;
    }
    await openNoticeCenter(context);
  }

  /// 新私信：顶上弹一条 prism 横幅，点开直达对应本地会话。
  void _onIncomingDm(List<ImIncomingEvent> events) {
    if (!mounted || events.isEmpty) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final first = events.first;
    final text = events.length == 1
        ? '${first.peerName}：${first.preview}'
        : '${first.peerName}：${first.preview}（共 ${events.length} 条新私信）';
    BannerHost.maybeOf(context)?.show(
      text,
      onTap: () {
        if (!mounted) return;
        unawaited(
          openPrivateChat(
            context,
            uid: first.peerUid,
            nameShow: first.peerName,
            portrait: first.peerPortrait,
          ),
        );
      },
    );
  }

  /// 新通知：顶上弹一条 prism 横幅，点开进通知中心。
  void _onHeadsUp(List<NoticeItem> fresh) {
    if (!mounted || fresh.isEmpty) return;
    // 只在主界面（没有盖着别的页面）弹，别在图看页、登录页上面挡一层。
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final first = fresh.first;
    final text = fresh.length == 1
        ? '${first.userName} ${first.action}'
        : '${first.userName} ${first.action}，还有 ${fresh.length - 1} 条新通知';
    BannerHost.maybeOf(context)?.show(
      text,
      onTap: () {
        if (mounted) unawaited(openNoticeCenter(context));
      },
    );
  }

  /// 更新后首次启动先显示一次软件交流群提示，关闭后再检查更新，避免两个
  /// 弹窗叠在一起。新装用户会等欢迎页与「求 Star」页结束后才走到这里。
  void _scheduleStartupPrompts() {
    if (_promptsScheduled) return;
    _promptsScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_runStartupPrompts());
    });
  }

  Future<void> _runStartupPrompts() async {
    final settings = context.read<FrostedSettings>();
    if (!settings.communityGroupPromptSeen) {
      settings.applyCommunityGroupPromptSeen(true);
      await showCommunityGroupDialog(context);
    }
    if (!mounted) return;
    await _notifyUpdateIfAny();
  }

  /// 冷启动静默检查一次更新；有新版本就弹一条横幅（同一版本只提醒一次）。
  Future<void> _notifyUpdateIfAny() async {
    if (_autoUpdateTriggered || !mounted) return;
    _autoUpdateTriggered = true;
    if (!context.read<FrostedSettings>().autoCheckUpdates) return;
    final updater = context.read<FrostedUpdater>();
    await updater.check();
    if (!mounted || !updater.hasUpdate || !updater.shouldNotify) return;
    final info = updater.latest!;
    await updater.markNotified();
    if (!mounted) return;
    showFrostedToast(
      context,
      '发现新版本 v${info.version}，可在「设置 → 应用更新」里查看',
      level: BannerLevel.info,
    );
  }

  Future<void> _handleInitialDeepLink() async {
    final link = await NativeChannels.consumeInitialDeepLink();
    if (link != null && link.isNotEmpty && mounted) {
      unawaited(openTiebaUrl(context, link));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _deepLinkSub?.cancel();
    _noticeTapSub?.cancel();
    _shortcutSub?.cancel();
    _detailPane.dispose();
    _autoSign?.dispose();
    _autoSign = null;
    if (_notices?.onHeadsUp == _onHeadsUp) _notices?.onHeadsUp = null;
    if (_notices?.onSystemNotify == _onSystemNotify) {
      _notices?.onSystemNotify = null;
    }
    _notices?.onClearSystemNotices = null;
    if (_im?.onIncomingMessages == _onIncomingDm) {
      _im?.onIncomingMessages = null;
    }
    _im?.onMiscNoticePush = null;
    super.dispose();
  }

  void _onDockSelected(int position) {
    context.read<ChromeController>().setHidden(false);
    final tab = _tabAt(position);
    if (tab == null || tab == _currentTab) return;
    setState(() => _currentTab = tab);
  }

  /// 底栏第 [position] 格当前装的是哪一页；顺序来自设置，随时可能变。
  DockTab? _tabAt(int position) {
    final tabs = context.read<FrostedSettings>().visibleDockTabs;
    if (position < 0 || position >= tabs.length) return null;
    return tabs[position];
  }

  /// 「首页」「动态」「消息」双击导航图标回到顶部并手动刷新，「我的」保持单击切页。
  void _onNavDoubleTap(int position) {
    final tab = _tabAt(position);
    if (tab == null) return;
    final chrome = context.read<ChromeController>();
    chrome.setHidden(false);
    if (_currentTab != tab) {
      setState(() => _currentTab = tab);
    }
    switch (tab) {
      case DockTab.home:
        chrome.requestHomeRefresh();
      case DockTab.feed:
        chrome.requestFeedRefresh();
      case DockTab.notifications:
        chrome.requestNotificationsRefresh();
      case DockTab.me:
        break;
    }
  }

  /// 长按「我的」快速切账号。
  void _onNavLongPress(int position) {
    final tab = _tabAt(position);
    if (tab != DockTab.me) return;
    if (!context.read<FrostedSettings>().quickSwitchAccount) return;
    if (!context.read<FrostedStore>().isLoggedIn) return;
    if (mounted) unawaited(_quickSwitchAccount());
  }

  Future<void> _quickSwitchAccount() async {
    final store = context.read<FrostedStore>();
    final list = store.accounts;
    if (list.length < 2) {
      showFrostedToast(context, '只有一个账号，可在「设置 → 账号管理」添加更多账号');
      return;
    }
    Haptics.mediumImpact();
    final activeUid = store.activeUid;
    final picked = await showFrostedChoices<String>(
      context,
      title: '快速切换账号',
      choices: [
        for (final acc in list)
          FrostedChoice(
            value: acc.uid,
            label: acc.displayName,
            subtitle: acc.uid == activeUid ? '当前账号' : 'UID ${acc.uid}',
            leading: Avatar(url: acc.portrait, size: 28),
            selected: acc.uid == activeUid,
          ),
      ],
    );
    if (picked == null || picked == activeUid || !mounted) return;
    await store.switchAccount(picked);
    if (mounted) {
      showFrostedToast(
        context,
        '已切换到 ${store.currentAccount?.displayName ?? ''}',
      );
    }
  }

  /// 每一格对应的页面；key 只跟账号走，重排不会重建页面状态。
  Widget _pageOf(DockTab tab, String accountKey) => switch (tab) {
    DockTab.home => HomePage(key: ValueKey('home-$accountKey')),
    DockTab.feed => FeedPage(key: ValueKey('feed-$accountKey')),
    DockTab.notifications => NotificationsPage(
      key: ValueKey('msg-$accountKey'),
    ),
    DockTab.me => MePage(key: ValueKey('me-$accountKey')),
  };

  /// 收起「求 Star」页：一次性，之后由主壳接管。
  void _dismissStarAsk() {
    if (!_showStarAsk) return;
    setState(() => _showStarAsk = false);
  }

  @override
  Widget build(BuildContext context) {
    // 仅订阅主壳关心的最小字段集合，避免进吧历史写入、无关设置调整或顶/底栏显隐触发四栏整树重建。
    final (:isLoggedIn, :accountKey, :portrait, :accountName) = context
        .select<
          FrostedStore,
          ({
            bool isLoggedIn,
            String accountKey,
            String portrait,
            String accountName,
          })
        >(
          (s) => (
            isLoggedIn: s.isLoggedIn,
            accountKey: s.activeUid ?? 'guest',
            portrait: s.isLoggedIn ? (s.currentAccount?.portrait ?? '') : '',
            accountName: s.isLoggedIn
                ? (s.currentAccount?.displayName ?? '')
                : '',
          ),
        );
    final (
      :profileTabAvatar,
      :visibleTabsSig,
      :uiStyle,
      :v2WelcomeShown,
      :liquidGlass,
      :dockGlassStyle,
      :dockFrostAmount,
      :dockRefractionAmount,
      :dockLayout,
      :autoHideBottomBar,
      :hasBackground,
    ) = context
        .select<
          FrostedSettings,
          ({
            bool profileTabAvatar,
            String visibleTabsSig,
            UiStyle uiStyle,
            bool v2WelcomeShown,
            LiquidGlassLevel liquidGlass,
            DockGlassPreset dockGlassStyle,
            double dockFrostAmount,
            double dockRefractionAmount,
            DockLayout dockLayout,
            bool autoHideBottomBar,
            bool hasBackground,
          })
        >(
          (s) => (
            profileTabAvatar: s.profileTabAvatar,
            visibleTabsSig: s.visibleDockTabs.map((t) => t.name).join(','),
            uiStyle: s.uiStyle,
            v2WelcomeShown: s.v2WelcomeShown,
            liquidGlass: s.liquidGlass,
            dockGlassStyle: s.dockGlassStyle,
            dockFrostAmount: s.dockFrostAmount,
            dockRefractionAmount: s.dockRefractionAmount,
            dockLayout: s.dockLayout,
            autoHideBottomBar: s.autoHideBottomBar,
            hasBackground: storedImageExists(s.backgroundImagePath),
          ),
        );
    final isM3 = uiStyle == UiStyle.material3;
    final disabled = context.disableAnimations;

    if (!v2WelcomeShown) {
      return const OnboardingPage();
    }

    // 欢迎页看完以后才轮到「求 Star」页：第二次进入弹一次，之后永不再弹。
    if (_showStarAsk) {
      return StarRequestPage(onDone: _dismissStarAsk);
    }

    _scheduleStartupPrompts();

    final dockAvatar = profileTabAvatar && isLoggedIn ? portrait : '';
    final tabs = [
      for (final name in visibleTabsSig.split(',')) ?DockTab.byName(name),
    ];
    // 隐藏「动态」入口后可能正停在被收起的那一格上，落回第一格。
    if (tabs.isNotEmpty && !tabs.contains(_currentTab)) {
      _currentTab = tabs.first;
    }
    final selected = tabs.indexOf(_currentTab);
    final glassStyle = dockGlassStyle == DockGlassPreset.crystal
        ? NavigationDockGlassStyle.crystal(
            frost: dockFrostAmount,
            refraction: dockRefractionAmount,
          )
        : const NavigationDockGlassStyle.prism();
    final dockStyle = switch (dockLayout) {
      DockLayout.floating => NavigationDockStyle.floating,
      DockLayout.fixed => NavigationDockStyle.fixed,
    };

    final tabs_ = TabCrossFadeHost(
      index: selected < 0 ? 0 : selected,
      children: [for (final tab in tabs) _pageOf(tab, accountKey)],
    );
    final twoPane = context.canShowTwoPane;
    final unreadNotices = context.select<NoticeCenter, int>(
      (c) => c.unreadCount,
    );
    final unreadDm = context.select<ImCenter, int>((c) => c.totalUnreadCount);
    final totalUnread = unreadNotices + unreadDm;
    final messageBadge = totalUnread <= 0
        ? null
        : (totalUnread > 99 ? '99+' : '$totalUnread');
    final noticeBadge = unreadNotices <= 0
        ? null
        : (unreadNotices > 99 ? '99+' : '$unreadNotices');
    final railLeadingActions = <SidebarAction>[
      SidebarAction(
        tooltip: isLoggedIn
            ? (accountName.isNotEmpty ? accountName : '我的')
            : '登录账号',
        label: isLoggedIn
            ? (accountName.isNotEmpty ? accountName : '我的')
            : '登录',
        glyph: FrostedGlyphs.person,
        icon: isLoggedIn && portrait.isNotEmpty
            ? Avatar(url: portrait, size: 30)
            : null,
        onTap: () {
          if (!isLoggedIn) {
            unawaited(openLogin(context));
            return;
          }
          final meIndex = tabs.indexOf(DockTab.me);
          if (meIndex >= 0) {
            _onDockSelected(meIndex);
          } else {
            unawaited(openSettingsAccount(context));
          }
        },
        onLongPress: isLoggedIn
            ? () {
                if (!context.read<FrostedSettings>().quickSwitchAccount) return;
                if (mounted) unawaited(_quickSwitchAccount());
              }
            : null,
      ),
      SidebarAction(
        tooltip: '通知中心',
        glyph: FrostedGlyphs.bell,
        badge: noticeBadge,
        onTap: () => unawaited(openNoticeCenter(context)),
      ),
      SidebarAction(
        tooltip: '搜索',
        glyph: FrostedGlyphs.search,
        onTap: () => unawaited(openSearch(context)),
      ),
    ];
    final rawHomeFab = _currentTab == DockTab.home && isLoggedIn
        ? ListenableBuilder(
            listenable: okSignController,
            builder: (context, _) {
              final running = okSignController.running;
              final frac = okSignController.progress;
              final allOnHome = context.select<FrostedSettings, bool>(
                (s) => s.okSignAllAccountsOnHome,
              );
              final accountCount = context.select<FrostedStore, int>(
                (s) => s.accounts.where((a) => a.bduss.isNotEmpty).length,
              );
              final tip = running
                  ? okSignController.summaryLine
                  : (allOnHome && accountCount > 1
                        ? '全部账号一键签到（长按切换）'
                        : (accountCount > 1 ? '一键签到（长按切换全部账号）' : '一键签到'));
              return FrostedGlassFab(
                tooltip: tip,
                onPressed: () => unawaited(runOneClickOkSign(context)),
                onLongPress: accountCount > 1
                    ? () => unawaited(showOkSignModeSheet(context))
                    : null,
                icon: running
                    ? _FabSignProgressIcon(fraction: frac)
                    : const GlyphIcon(FrostedGlyphs.calendarCheck, size: 24),
              );
            },
          )
        : null;
    final homeFab = rawHomeFab != null && twoPane
        ? _DetailAwareFab(pane: _detailPane, child: rawHomeFab)
        : rawHomeFab;

    return ListenableBuilder(
      listenable: _detailPane,
      // 平板右栏开着时先把系统返回交给它：先退右栏自己的页面栈，再清空右栏；
      // 右栏空了才走原来的返回（退根路由或退出应用）。
      builder: (context, child) => PopScope(
        canPop: !(twoPane && _detailPane.hasContent),
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          _detailPane.handleBack();
        },
        child: child!,
      ),
      child: Surface(
        color: hasBackground
            ? const Color(0x00000000)
            : SurfaceLevel.page.colorOf(context.colorScheme, m3: isM3),
        child: AdaptiveShellScaffold(
          body: twoPane
              ? DetailPaneScope(
                  controller: _detailPane,
                  child: TwoPaneScaffold(
                    master: tabs_,
                    detail: NotificationListener<NavigationNotification>(
                      // 右栏自己的 Navigator 退回首屏时会向上发 canHandlePop=false，
                      // 但外层 PopScope 仍负责清空右栏，必须拦住免得覆盖根级返回状态。
                      onNotification: (_) => true,
                      child: DetailPane(
                        controller: _detailPane,
                        placeholder: const _DetailPlaceholder(),
                      ),
                    ),
                  ),
                )
              : tabs_,
          destinations: [
            for (final tab in tabs)
              NavigationDockDestination(
                glyph: tab.glyph,
                label: tab.label,
                badge: tab == DockTab.notifications ? messageBadge : null,
                icon: tab == DockTab.me && dockAvatar.isNotEmpty
                    ? Avatar(url: dockAvatar, size: 28)
                    : null,
              ),
          ],
          selectedIndex: selected < 0 ? 0 : selected,
          onSelected: _onDockSelected,
          onDoubleTap: _onNavDoubleTap,
          onLongPress: _onNavLongPress,
          railLeadingActions: railLeadingActions,
          // 开双栏时不再收窄成内容列：左右两栏本来就各自够窄，
          // 再把整对框进 840 只会浪费平板给的空间。
          capped: !twoPane,
          floatingActionButton: homeFab,
          reserveFloatingFabSlot: isM3 && isLoggedIn,
          tintSelection:
              liquidGlass != LiquidGlassLevel.off &&
              dockGlassStyle == DockGlassPreset.crystal,
          glassStyle: glassStyle,
          // 只有手机形态有底栏，滚动隐藏的动画也只对底栏有意义；
          // 侧边栏收起来就等于把导航收没了，不做这件事。
          // 「滚动时自动隐藏底栏」关掉时，顶栏照旧可以随滚动收起，
          // 底栏始终留在原位（IgnorePointer 也跟着放开）。
          dockWrapper: (context, dock) => Selector<ChromeController, bool>(
            selector: (_, chrome) => chrome.hidden,
            builder: (context, hidden, child) {
              final hide = hidden && autoHideBottomBar;
              return IgnorePointer(
                ignoring: hide,
                child: FrostedSlideHidden(
                  hidden: hide,
                  offset: const Offset(0, 1),
                  duration: disabled
                      ? Duration.zero
                      : const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  child: isM3
                      ? child!
                      : AnimatedLiquidGlassFade(
                          opacity: hide ? 0 : 1,
                          duration: disabled
                              ? Duration.zero
                              : const Duration(milliseconds: 160),
                          child: child,
                        ),
                ),
              );
            },
            child: dock,
          ),
          dockStyle: dockStyle,
        ),
      ),
    );
  }
}

/// 平板双栏右栏打开详情页时隐藏右下角主壳 FAB，避免遮挡详情页底部回复/排序按钮。
class _FabSignProgressIcon extends StatelessWidget {
  const _FabSignProgressIcon({required this.fraction});

  final double? fraction;

  @override
  Widget build(BuildContext context) {
    final fg = context.colorScheme.onPrimary;
    if (fraction == null) {
      return ActivityIndicator(size: 20, color: fg);
    }
    return CustomPaint(
      size: const Size.square(24),
      painter: _ProgressRingPainter(
        fraction: fraction!.clamp(0.0, 1.0),
        color: fg,
        trackColor: fg.withValues(alpha: 0.28),
      ),
    );
  }
}

class _ProgressRingPainter extends CustomPainter {
  const _ProgressRingPainter({
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  final double fraction;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 2.6;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    final valuePaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawOval(rect, trackPaint);
    canvas.drawArc(rect, -1.5707963267948966, fraction * 6.283185307179586, false, valuePaint);
  }

  @override
  bool shouldRepaint(_ProgressRingPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor;
}

class _DetailAwareFab extends StatelessWidget {
  const _DetailAwareFab({required this.pane, required this.child});

  final DetailPaneController pane;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = context.disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return ListenableBuilder(
      listenable: pane,
      child: child,
      builder: (context, fab) {
        final hidden = pane.hasContent;
        return IgnorePointer(
          ignoring: hidden,
          child: AnimatedOpacity(
            opacity: hidden ? 0 : 1,
            duration: duration,
            curve: Curves.easeOutCubic,
            child: AnimatedScale(
              scale: hidden ? 0.85 : 1,
              duration: duration,
              curve: Curves.easeOutCubic,
              child: fab,
            ),
          ),
        );
      },
    );
  }
}

/// 平板右栏还没选中任何内容时的占位。
class _DetailPlaceholder extends StatelessWidget {
  const _DetailPlaceholder();

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final muted = scheme.onSurfaceVariant.withValues(alpha: 0.6);
    return ColoredBox(
      color: SurfaceLevel.page.colorOf(scheme),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlyphIcon(FrostedGlyphs.forum, size: 40, color: muted),
            const SizedBox(height: 12),
            Text(
              '从左边挑一个帖子',
              style: AppTextStyle.subheadline
                  .of(context)
                  .copyWith(color: muted),
            ),
          ],
        ),
      ),
    );
  }
}
