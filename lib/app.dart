import 'dart:async';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';

import 'core/platform.dart';
import 'core/smart_links.dart';
import 'data/custom_images.dart';
import 'data/im_center.dart';
import 'data/im_socket.dart';
import 'data/local_db.dart';
import 'data/media_saver.dart';
import 'data/monet_color.dart';
import 'data/notice_center.dart';
import 'data/repo.dart';
import 'data/custom_font.dart';
import 'data/settings.dart';
import 'data/sticker_store.dart';
import 'data/store.dart';
import 'data/updater.dart';
import 'ui/chrome.dart';
import 'ui/desktop_shortcuts.dart';
import 'ui/hue_cycle.dart';
import 'ui/localizations.dart';
import 'ui/predictive_back.dart';
import 'ui/right_click_long_press.dart';
import 'ui/routes.dart';
import 'ui/scroll_activity.dart';
import 'ui/shell.dart';
import 'ui/theme.dart';
import 'ui/widgets/app_background.dart';
import 'ui/widgets/common.dart';

/// 桌面形态判定见 `core/platform.dart`；这里转出，页面侧照旧只 import app.dart。
export 'core/platform.dart' show frostedIsAndroid, frostedIsDesktop;

class _FrostedScrollBehavior extends ScrollBehavior {
  const _FrostedScrollBehavior();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => child;

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics();
}

class TiebaFrostedApp extends StatefulWidget {
  const TiebaFrostedApp({
    super.key,
    required this.settings,
    required this.store,
    required this.db,
    required this.mediaSaver,
    required this.repo,
    required this.updater,
    this.autoConnectIm = false,
    this.imWsConnector,
  });

  final FrostedSettings settings;
  final FrostedStore store;
  final LocalDb db;
  final MediaSaver mediaSaver;
  final TiebaRepo repo;
  final FrostedUpdater updater;

  /// 冷启动时是否自动建立私信 WebSocket 长连接（生产入口 `main.dart` 开启，单测默认关闭以免外联）。
  final bool autoConnectIm;
  final ImWebSocketConnector? imWsConnector;

  @override
  State<TiebaFrostedApp> createState() => _TiebaFrostedAppState();
}

class _TiebaFrostedAppState extends State<TiebaFrostedApp>
    with WidgetsBindingObserver {
  final Map<String, ThemeData> _themes = {};
  String _lastClipboardText = '';
  bool _clipboardPromptOpen = false;

  /// 色相循环每一格的 ThemeData：按「明暗 + 配色风格」缓存，配上当时是第几格。
  ///
  /// [ThemeData] 没有 ==，每次新建都是新身份，等于全树重建；同一格里只要有一
  /// 次无关的 build 走到这里，就会白换一次主题、白叠一层过渡。
  final Map<String, ({int step, ThemeData theme})> _cycleThemes = {};

  /// 根级滚动开关：色相循环在滚动期间不跳拍。
  final ScrollActivityGate _scrollGate = ScrollActivityGate();

  /// 桌面快捷键要能返回上一页，得拿到根 Navigator。
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final HueCycleDriver _hue;
  Color? _monetLight;
  Color? _monetDark;

  /// 从自定义背景图取出的浅 / 深两档 Monet 种子色；种子变化时重算。
  ({int light, int dark})? _imageMonetSeeds;
  int _imageMonetBase = 0;
  String _seedTriedPath = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _hue = HueCycleDriver(paused: _huePaused, recover: _scrollGate.reset);
    _hue.addListener(_onHueTick);
    widget.settings.addListener(_onSettingsChanged);
    _refreshImageMonet();
    _syncHueCycle();
    _ensureBackgroundSeed();
    unawaited(_loadMonet());
  }

  Future<void> _loadMonet() async {
    try {
      final seeds = await DynamicColorPlugin.getSystemSeeds();
      if (!mounted || seeds == null) return;
      systemMonetLightSeed = seeds.light;
      systemMonetDarkSeed = seeds.dark;
      setState(() {
        _monetLight = seeds.light;
        _monetDark = seeds.dark;
        _themes.clear();
        _cycleThemes.clear();
      });
    } on Object {
      // 非 Android 12+ 设备回退默认贴吧蓝
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.settings.removeListener(_onSettingsChanged);
    _canHandlePopNotifier.dispose();
    _hue
      ..removeListener(_onHueTick)
      ..dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        widget.settings.clipboardQuickJump) {
      unawaited(_checkClipboardLink());
    }
  }

  Future<void> _checkClipboardLink() async {
    if (_clipboardPromptOpen) return;
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final raw = data?.text?.trim() ?? '';
      if (raw.isEmpty || raw == _lastClipboardText) return;
      final hit = extractTiebaClipboardLink(raw);
      if (hit == null) return;
      _lastClipboardText = raw;
      final navContext = _navigatorKey.currentContext;
      if (navContext == null || !mounted || !navContext.mounted) return;
      _clipboardPromptOpen = true;
      final jump = await showFrostedConfirm(
        navContext,
        title: '检测到剪贴板贴吧链接',
        message: '${hit.label}\n${hit.rawUrl}',
        confirmText: '立即前往',
      );
      _clipboardPromptOpen = false;
      if (jump == true && navContext.mounted) {
        await openTiebaUrl(navContext, hit.rawUrl);
      }
    } on Object {
      _clipboardPromptOpen = false;
    }
  }

  void _onHueTick() {
    if (mounted) setState(() {});
  }

  /// 色相跳步前要确认的两件事：应用在前台，且用户没有在滚动。
  bool _huePaused() {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return true;
    return _scrollGate.isScrolling;
  }

  /// 最近一次由路由通知上报的「框架能否自行响应返回」，供国产 ROM 边缘避让与
  /// 应用内边缘兜底返回同步。
  bool _canHandlePop = false;
  final ValueNotifier<bool> _canHandlePopNotifier = ValueNotifier<bool>(false);
  bool _lastReduceMotion = false;

  void _syncPredictiveBack() {
    final enabled = widget.settings.predictiveBack && !_lastReduceMotion;
    PredictiveBack.enabled = enabled;
    PredictiveBackCompat.sync(enabled: enabled, canPop: _canHandlePop);
  }

  void _onSettingsChanged() {
    _refreshImageMonet();
    _syncHueCycle();
    if (!widget.settings.backgroundMonet) _seedTriedPath = '';
    _ensureBackgroundSeed();
    _syncPredictiveBack();
  }

  bool _onNavigationNotification(NavigationNotification notification) {
    _canHandlePop = notification.canHandlePop;
    _canHandlePopNotifier.value = notification.canHandlePop;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.detached) {
      unawaited(
        SystemNavigator.setFrameworkHandlesBack(notification.canHandlePop),
      );
    }
    _syncPredictiveBack();
    return true;
  }

  void _refreshImageMonet() {
    final settings = widget.settings;
    final base = settings.backgroundImagePath.isEmpty
        ? 0
        : settings.backgroundSeed;
    if (base == _imageMonetBase) return;
    _imageMonetBase = base;
    _imageMonetSeeds = base == 0 ? null : monetSeedsFromArgb(base);
  }

  void _ensureBackgroundSeed() {
    final settings = widget.settings;
    final path = settings.backgroundImagePath;
    if (!settings.backgroundMonet ||
        settings.backgroundSeed != 0 ||
        !storedImageExists(path) ||
        _seedTriedPath == path) {
      return;
    }
    _seedTriedPath = path;
    unawaited(() async {
      final seed = await extractMonetSeedFromFile(path);
      if (!mounted || widget.settings.backgroundImagePath != path) return;
      if (seed != 0 && widget.settings.backgroundSeed == 0) {
        await widget.settings.setBackgroundSeed(seed);
      } else if (seed == 0 && widget.settings.backgroundMonet) {
        widget.settings.markBackgroundSeedFailed();
      }
    }());
  }

  bool _imageMonetActive(FrostedSettings settings) =>
      settings.backgroundMonet &&
      storedImageExists(settings.backgroundImagePath) &&
      _imageMonetSeeds != null;

  void _syncHueCycle() {
    if (widget.settings.accentColor == accentHueCycle &&
        !_imageMonetActive(widget.settings)) {
      _hue.start();
    } else {
      _hue.stop();
    }
  }

  ThemeData _themeFor(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final settings = widget.settings;
    final uiStyle = settings.uiStyle;
    final pureBlack = settings.pureBlack;
    final contrastLevel = settings.contrastLevel;
    final m3Glass = settings.m3GlassConfig;
    final configured = settings.accentColor;
    final style = settings.activeColorStyle;
    final backdrop = storedImageExists(settings.backgroundImagePath);
    final imageMonetActive = _imageMonetActive(settings);
    if (!imageMonetActive && configured == accentHueCycle) {
      return _cycleTheme(
        brightness,
        _hue.ticks % hueCycleSteps,
        style,
        uiStyle: uiStyle,
        contrastLevel: contrastLevel.value,
        pureBlack: pureBlack,
        m3Glass: m3Glass,
        backdrop: backdrop,
      );
    }
    Color? exactAccent;
    int argb;
    if (imageMonetActive) {
      final seeds = _imageMonetSeeds!;
      argb = dark ? seeds.dark : seeds.light;
      exactAccent = Color(argb);
    } else {
      final monet = dark ? _monetDark : _monetLight;
      argb = configured == 0 && monet != null
          ? monet.toARGB32()
          : accentArgbAt(configured, dark: dark);
      exactAccent = configured == 0 ? monet : null;
    }
    final fontFamily = CustomFontService.activeFontFamily;
    // 字体缩放由 PrismApp.textScale 独立驱动，不放进 ThemeData 缓存键，
    // 避免拖动字号滑块时触发全屏 ThemeCrossFade 截屏重绘。
    // 仅在 M3 背景图模式下才把毛玻璃 mode/opacity 写入 ThemeData 缓存键；
    // 无背景图或拖动模糊滑杆时绝不换 ThemeData 身份，避免触发全屏 ThemeCrossFade 截屏拖影。
    final glassKey = uiStyle == UiStyle.material3 && backdrop
        ? '-${m3Glass.mode.indexValue}-${(m3Glass.opacity * 100).round()}'
        : '';
    final key =
        '${brightness.name}-${uiStyle.index}-$argb-${style.index}-${contrastLevel.index}-${pureBlack ? 1 : 0}-${backdrop ? 1 : 0}-${exactAccent?.toARGB32() ?? 0}-${fontFamily ?? ''}$glassKey';
    if (_themes.length > 16) _themes.clear();
    return _themes.putIfAbsent(
      key,
      () => frostedTheme(
        brightness: brightness,
        accentArgb: argb,
        style: style,
        uiStyle: uiStyle,
        contrastLevel: contrastLevel.value,
        pureBlack: pureBlack,
        m3Glass: m3Glass,
        exactAccent: exactAccent,
        backdrop: backdrop,
        fontFamily: fontFamily,
      ),
    );
  }

  /// 色相循环的 ThemeData：同一格内永远返回同一个对象。
  ThemeData _cycleTheme(
    Brightness brightness,
    int step,
    ColorStyle style, {
    UiStyle uiStyle = UiStyle.prism,
    double contrastLevel = 0.0,
    bool pureBlack = false,
    M3GlassConfig m3Glass = M3GlassConfig.subtle,
    bool backdrop = false,
  }) {
    final fontFamily = CustomFontService.activeFontFamily;
    // 仅在 M3 背景图模式下才把毛玻璃 mode/opacity 写入 ThemeData 缓存键；
    // 无背景图或拖动模糊滑杆时绝不换 ThemeData 身份，避免触发全屏 ThemeCrossFade 截屏拖影。
    final glassKey = uiStyle == UiStyle.material3 && backdrop
        ? '-${m3Glass.mode.indexValue}-${(m3Glass.opacity * 100).round()}'
        : '';
    final key =
        '${brightness.name}-${uiStyle.index}-${style.index}-${contrastLevel.toStringAsFixed(1)}-${pureBlack ? 1 : 0}-${backdrop ? 1 : 0}-${fontFamily ?? ''}$glassKey';
    final cached = _cycleThemes[key];
    if (cached != null && cached.step == step) return cached.theme;
    final theme = frostedTheme(
      brightness: brightness,
      accentArgb: hueCycleArgb(step, dark: brightness == Brightness.dark),
      style: style,
      uiStyle: uiStyle,
      contrastLevel: contrastLevel,
      pureBlack: pureBlack,
      m3Glass: m3Glass,
      backdrop: backdrop,
      fontFamily: fontFamily,
    );
    if (_cycleThemes.length > 8) _cycleThemes.clear();
    _cycleThemes[key] = (step: step, theme: theme);
    return theme;
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<LocalDb>.value(value: widget.db),
        Provider<MediaSaver>.value(value: widget.mediaSaver),
        Provider<TiebaRepo>.value(value: widget.repo),
        ChangeNotifierProvider<FrostedSettings>.value(value: widget.settings),
        ChangeNotifierProvider<FrostedStore>.value(value: widget.store),
        ChangeNotifierProvider<FrostedUpdater>.value(value: widget.updater),
        // 通知中心：回复 / @提到 的未读、定时拉取与横幅都归它管；懒创建，第一次读它时才起。
        ChangeNotifierProvider<NoticeCenter>(
          create: (_) => NoticeCenter(
            repo: widget.repo,
            settings: widget.settings,
            store: widget.store,
          ),
        ),
        // 本地私信中枢：WS 长连接、收件箱增量同步、SQLite 持久化与实时横幅。
        ChangeNotifierProvider<ImCenter>(
          create: (_) => ImCenter(
            repo: widget.repo,
            store: widget.store,
            db: widget.db,
            device: widget.repo.api.device,
            wsConnector: widget.imWsConnector,
            autoConnect: widget.autoConnectIm,
          ),
        ),
        ChangeNotifierProvider<ChromeController>(
          create: (_) => ChromeController(),
        ),
        ChangeNotifierProvider<StickerStore>(
          create: (_) => StickerStore(widget.db),
        ),
      ],
      child:
          Selector<
            FrostedSettings,
            ({
              UiStyle uiStyle,
              bool pureBlack,
              M3ContrastLevel contrastLevel,
              M3GlassConfig m3Glass,
              M3DockLayout m3DockLayout,
              int darkMode,
              int accentColor,
              ColorStyle colorStyle,
              ColorStyle m3ColorStyle,
              double fontScale,
              LiquidGlassLevel liquidGlass,
              TabletLayout tabletLayout,
              double cornerScale,
              bool reduceMotion,
              bool predictiveBack,
              String backgroundImagePath,
              bool backgroundMonet,
              int backgroundSeed,
              String customFontPath,
            })
          >(
            selector: (_, s) => (
              uiStyle: s.uiStyle,
              pureBlack: s.pureBlack,
              contrastLevel: s.contrastLevel,
              m3Glass: s.m3GlassConfig,
              m3DockLayout: s.m3DockLayout,
              darkMode: s.darkMode,
              accentColor: s.accentColor,
              colorStyle: s.colorStyle,
              m3ColorStyle: s.m3ColorStyle,
              fontScale: s.fontScale,
              liquidGlass: s.liquidGlass,
              // 屏幕形态变了要整棵树换骨架，所以它得在订阅里。
              tabletLayout: s.tabletLayout,
              // 圆角是一个 InheritedWidget，改它时只让读圆角的部件重建。
              cornerScale: s.cornerScale,
              // 动效开关要传进 MediaQuery，整棵树按它决定动画时长。
              reduceMotion: s.reduceMotion,
              predictiveBack: s.predictiveBack,
              backgroundImagePath: s.backgroundImagePath,
              backgroundMonet: s.backgroundMonet,
              backgroundSeed: s.backgroundSeed,
              customFontPath: s.customFontPath,
            ),
            child: const FrostedShell(),
            builder: (context, slice, shell) {
              final themeMode = switch (slice.darkMode) {
                1 => ThemeMode.light,
                2 => ThemeMode.dark,
                _ => ThemeMode.system,
              };
              final liquidGlass = switch (slice.liquidGlass) {
                LiquidGlassLevel.off => null,
                LiquidGlassLevel.standard => LiquidGlassQuality.standard,
                LiquidGlassLevel.ultra => LiquidGlassQuality.ultra,
              };
              final imageMonetActive = _imageMonetActive(widget.settings);
              return AppCorners(
                scale: slice.cornerScale,
                child: PrismApp(
                  title: 'TiebaFrosted',
                  navigatorKey: _navigatorKey,
                  onNavigationNotification: _onNavigationNotification,
                  debugShowCheckedModeBanner: false,
                  theme: _themeFor(Brightness.light),
                  darkTheme: _themeFor(Brightness.dark),
                  themeMode: themeMode,
                  uiStyle: slice.uiStyle,
                  pureBlack: slice.pureBlack,
                  contrastLevel: slice.contrastLevel,
                  m3Glass: slice.m3Glass,
                  m3DockLayout: slice.m3DockLayout,
                  hasBackdrop: storedImageExists(slice.backgroundImagePath),
                  // 色相循环每 600ms 换一次主题：这时不能让主题过渡把上一帧截图
                  // 叠在新主题上淡出——那层全屏快照正好压在滚动内容上，就是拖影。
                  // 一次性的换肤（换强调色、切深浅色）仍然走完整过渡。
                  themeCrossFade:
                      slice.accentColor != accentHueCycle || imageMonetActive,
                  textScale: slice.fontScale,
                  minTextScale: 0.85,
                  maxTextScale: 1.3,
                  liquidGlass: slice.uiStyle == UiStyle.material3
                      ? null
                      : liquidGlass,
                  localizationsDelegates: FrostedUiLocalizations.delegates,
                  supportedLocales: const [Locale('zh', 'CN')],
                  locale: const Locale('zh', 'CN'),
                  builder: (context, child) {
                    final size = MediaQuery.sizeOf(context);
                    // 平板模式（设置 → 平板模式）决定这一棵树的**形态**：
                    // auto 交给尺寸（桌面看宽度、触屏看短边），tablet / phone 直接钉死。
                    // 弹窗口径（ViewScope.isMobile）只跟桌面有关：触屏设备无论手机还是
                    // 平板都用手机口径的弹窗，钉成平板的手机也一样，否则同一份布局会在
                    // 两种设备上长得不一样。
                    final layout = switch (slice.tabletLayout) {
                      TabletLayout.auto => AdaptiveLayout.auto,
                      TabletLayout.tablet => AdaptiveLayout.tablet,
                      TabletLayout.phone => AdaptiveLayout.phone,
                    };
                    final tablet = usesTabletLayoutFor(size, layout: layout);
                    final mobile = frostedIsDesktop ? !tablet : true;
                    final reduceMotion =
                        (MediaQuery.maybeDisableAnimationsOf(context) ??
                            false) ||
                        slice.reduceMotion;
                    if (_lastReduceMotion != reduceMotion) {
                      _lastReduceMotion = reduceMotion;
                      _syncPredictiveBack();
                    }
                    // 包在 PrismApp 的 builder 里：Navigator、弹窗、底栏和所有
                    // 页面都在它下面，MediaQuery.disableAnimations 一改就一起生效。
                    //
                    // 外面再套一层滚动汇总：所有页面的 Scrollable 都把通知冒泡到
                    // 这里，色相循环据此在滑动/惯性期间不跳拍。
                    final content = ScrollActivityListener(
                      gate: _scrollGate,
                      child: MediaQuery(
                        data: MediaQuery.of(
                          context,
                        ).copyWith(disableAnimations: reduceMotion),
                        child: AdaptiveLayoutScope(
                          layout: layout,
                          child: ViewScope(
                            size: size,
                            isMobile: mobile,
                            child: ValueListenableBuilder<bool>(
                              valueListenable:
                                  PredictiveBackCompat.armedListenable,
                              builder: (context, armed, _) =>
                                  ValueListenableBuilder<bool>(
                                    valueListenable: _canHandlePopNotifier,
                                    builder: (context, canPop, _) =>
                                        RouteBackdropScope(
                                          builder: (_) =>
                                              const FrostedAppBackground(),
                                          child: Stack(
                                            fit: StackFit.expand,
                                            alignment: Alignment.topLeft,
                                            children: [
                                              const FrostedAppBackground(),
                                              // 原生让出边缘时由这里接管；原生可用、无可返回目标、关闭预测性返回或开启减少动效时完全不碰指针。
                                              PredictiveBackEdgeDetector(
                                                armed:
                                                    armed &&
                                                    frostedIsAndroid &&
                                                    canPop &&
                                                    slice.predictiveBack &&
                                                    !reduceMotion,
                                                canFallbackPop: canPop,
                                                child:
                                                    child ??
                                                    const SizedBox.shrink(),
                                              ),
                                            ],
                                          ),
                                        ),
                                  ),
                            ),
                          ),
                        ),
                      ),
                    );
                    if (frostedIsDesktop) {
                      // 桌面沿用 PrismApp 外层那套 BaseScrollBehavior：dragDevices
                      // 含鼠标、Scrollbar.ambient 常显。这里的手机行为（Clamping +
                      // 关掉 overscroll）会把滚动条一起吃掉。
                      return DesktopShortcuts(
                        navigatorKey: _navigatorKey,
                        child: RightClickLongPress(child: content),
                      );
                    }
                    return ScrollConfiguration(
                      behavior: const _FrostedScrollBehavior(),
                      child: content,
                    );
                  },
                  home: shell,
                ),
              );
            },
          ),
    );
  }
}
