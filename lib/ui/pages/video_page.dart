import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';

import '../../core/platform.dart';
import '../../data/media_saver.dart';
import '../../data/native_channels.dart';
import '../widgets/common.dart';
import '../widgets/glyphs.dart';
import '../widgets/inline_video.dart';
import '../widgets/press_scale.dart';
import '../widgets/profile_header.dart';
import '../widgets/video_seek_bar.dart';

/// 支持的播放倍速档位。
const List<double> videoPlaybackRates = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];

/// 长按临时倍速目标：常规档加速到 2.0x，已处于 2.0x 时进一步加速到 3.0x。
double videoLongPressBoostRate(double baseRate) =>
    baseRate < 2.0 ? 2.0 : 3.0;

/// 格式化播放倍速标签（如 `1.0x`、`1.25x`、`2.0x`）。
String formatVideoRate(double rate) {
  if ((rate - rate.roundToDouble()).abs() < 0.01) {
    return '${rate.toStringAsFixed(1)}x';
  }
  return '${rate}x';
}

/// 贴吧内置视频播放页：
/// - 播放/暂停（含双击画面暂停/继续）、防侧滑抢占的独立拖动进度条
/// - 横向滑动画面快进/快退（带时间预览浮窗）
/// - 倍速切换（0.5x–2.0x）+ 长按画面临时 2.0x/3.0x 倍速
/// - 静音切换、横屏沉浸全屏（返回键先退全屏）、控制条自动隐藏与视频保存
class VideoPage extends StatefulWidget {
  const VideoPage({
    super.key,
    required this.videoUrl,
    this.title = '视频播放',
    this.initialFullscreen = false,
  });

  final String videoUrl;
  final String title;

  /// 进入页面即切入沉浸全屏（信息流放大按钮直达全屏播放）。
  final bool initialFullscreen;

  @override
  State<VideoPage> createState() => _VideoPageState();
}

class _VideoPageState extends State<VideoPage> with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  /// 当前是否已向系统申请「保持屏幕常亮」。
  ///
  /// 视频在播（含倍速 / 拖动续播）时置 true，暂停、播完、出错、离开页面
  /// 或应用退后台都置回 false，避免影响系统自动息屏（issue #38-1）。
  bool _screenOn = false;

  bool _controlsVisible = true;
  bool _scrubbing = false;
  bool _muted = false;
  bool _fullscreen = false;
  double _rate = 1.0;
  double? _boostRate;
  Timer? _hideTimer;
  List<VideoPlaybackPlan> _plans = const [];
  int _planIndex = 0;
  bool _retryingPlan = false;
  int _initGen = 0;

  // 画面横向滑动快进预览
  Duration? _gestureSeekBase;
  Duration? _gestureSeekTarget;

  // 左/右竖滑亮度与音量手势 + Android 画中画（PiP）
  bool _brightnessModified = false;
  bool _pipSupported = false;
  bool _inPipMode = false;
  StreamSubscription<bool>? _pipSub;
  String? _verticalHudLabel;
  double? _verticalHudValue;
  bool? _verticalDraggingLeft;
  double _verticalBaseValue = 0.5;
  double _verticalAccumDy = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initialFullscreen) {
      _fullscreen = true;
      if (!frostedIsDesktop) {
        unawaited(
          SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
        );
      }
    }
    unawaited(_init());
    unawaited(_initPip());
  }

  Future<void> _initPip() async {
    final supported = await NativeChannels.isPipSupported();
    if (!mounted || !supported) return;
    setState(() => _pipSupported = true);
    _pipSub = NativeChannels.pipModeStream.listen((inPip) {
      if (!mounted) return;
      setState(() {
        _inPipMode = inPip;
        if (inPip) _controlsVisible = false;
      });
    });
  }

  Future<void> _enterPip() async {
    final ctrl = _controller;
    final ratio = ctrl != null && ctrl.value.aspectRatio > 0
        ? ctrl.value.aspectRatio
        : (16 / 9);
    final w = (ratio * 100).round().clamp(50, 220);
    final ok = await NativeChannels.enterPip(width: w, height: 100);
    if (!ok && mounted) {
      showFrostedToast(context, '当前系统暂不支持画中画小窗', level: BannerLevel.error);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncScreenAwake();
    } else {
      _setScreenAwake(false);
    }
  }

  void _setScreenAwake(bool enabled) {
    if (_screenOn == enabled) return;
    _screenOn = enabled;
    unawaited(NativeChannels.setKeepScreenOn(enabled));
  }

  void _syncScreenAwake() {
    final playing = _controller?.value.isPlaying ?? false;
    _setScreenAwake(playing && _error == null && mounted);
  }

  String get _resolvedUrl => widget.videoUrl.startsWith('//')
      ? 'https:${widget.videoUrl}'
      : widget.videoUrl;

  Future<void> _openExternally() async {
    final ok = await NativeChannels.openInBrowser(_resolvedUrl);
    if (!ok && mounted) {
      showFrostedToast(context, '没有找到可用的播放器或浏览器', level: BannerLevel.error);
    }
  }

  void _disposeControllerUnawaited(VideoPlayerController ctrl) {
    unawaited(() async {
      try {
        await ctrl.dispose();
      } on Object {
        // 忽略：插件不可用或已经释放。
      }
    }());
  }

  Future<void> _init() async {
    final gen = ++_initGen;
    final isHarmony = Platform.isAndroid
        ? await NativeChannels.isHarmonyOrHuawei()
        : false;
    if (!mounted || gen != _initGen) return;
    _plans = buildVideoPlaybackPlans(
      widget.videoUrl,
      isAndroid: Platform.isAndroid,
      preferPlatformView: isHarmony,
    );
    if (_plans.isEmpty) {
      setState(() {
        _error = '视频地址无效';
        _loading = false;
      });
      _setScreenAwake(false);
      return;
    }
    await _tryInitFrom(0, gen);
  }

  Future<void> _tryInitFrom(int startIndex, int gen) async {
    Object? lastError;
    for (var i = startIndex; i < _plans.length; i++) {
      if (!mounted || gen != _initGen) return;
      _planIndex = i;
      final ctrl = createTiebaVideoController(_plans[i]);
      try {
        await ctrl.initialize();
        if (!mounted || gen != _initGen) {
          _disposeControllerUnawaited(ctrl);
          return;
        }
        _controller = ctrl;
        ctrl.addListener(_onUpdate);
        if (_muted) await ctrl.setVolume(0.0);
        if ((_rate - 1.0).abs() >= 0.01) await ctrl.setPlaybackSpeed(_rate);
        await ctrl.play();
        if (!mounted || gen != _initGen) return;
        if (ctrl.value.hasError) {
          lastError = ctrl.value.errorDescription ?? '视频播放失败';
          ctrl.removeListener(_onUpdate);
          _controller = null;
          _disposeControllerUnawaited(ctrl);
          continue;
        }
        if (widget.initialFullscreen &&
            _fullscreen &&
            !frostedIsDesktop &&
            ctrl.value.aspectRatio >= 1.0) {
          unawaited(
            SystemChrome.setPreferredOrientations(const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ]),
          );
        }
        setState(() {
          _loading = false;
          _error = null;
        });
        _syncScreenAwake();
        _armAutoHide();
        return;
      } on Object catch (e) {
        lastError = e;
        ctrl.removeListener(_onUpdate);
        if (identical(_controller, ctrl)) _controller = null;
        _disposeControllerUnawaited(ctrl);
        if (e is MissingPluginException || e is UnimplementedError) {
          break;
        }
      }
    }
    if (!mounted || gen != _initGen) return;
    setState(() {
      _error = cleanError(lastError ?? StateError('视频暂时无法播放'));
      _loading = false;
    });
    _setScreenAwake(false);
  }

  void _onUpdate() {
    if (!mounted) return;
    final ctrl = _controller;
    if (ctrl != null && ctrl.value.hasError && !_retryingPlan) {
      final nextIndex = _planIndex + 1;
      if (nextIndex < _plans.length) {
        _retryingPlan = true;
        final failed = ctrl;
        final gen = _initGen;
        failed.removeListener(_onUpdate);
        _controller = null;
        _disposeControllerUnawaited(failed);
        setState(() {
          _loading = true;
          _error = null;
        });
        unawaited(
          _tryInitFrom(nextIndex, gen).whenComplete(() {
            _retryingPlan = false;
          }),
        );
        return;
      }
      setState(() {
        _error = ctrl.value.errorDescription ?? '视频播放失败';
        _loading = false;
      });
      _setScreenAwake(false);
      return;
    }
    setState(() {});
    _syncScreenAwake();
  }

  void _armAutoHide() {
    _hideTimer?.cancel();
    if (_scrubbing || !(_controller?.value.isPlaying ?? false)) return;
    _hideTimer = Timer(const Duration(milliseconds: 3500), () {
      if (mounted && _controlsVisible && !_scrubbing) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) {
      _armAutoHide();
    } else {
      _hideTimer?.cancel();
    }
  }

  Future<void> _togglePlayPause() async {
    final ctrl = _controller;
    if (ctrl == null) return;
    Haptics.selectionClick();
    if (ctrl.value.isPlaying) {
      await ctrl.pause();
      _hideTimer?.cancel();
      if (mounted && !_controlsVisible) {
        setState(() => _controlsVisible = true);
      }
    } else {
      final dur = ctrl.value.duration;
      if (dur > Duration.zero && ctrl.value.position >= dur) {
        await ctrl.seekTo(Duration.zero);
      }
      await ctrl.play();
      _armAutoHide();
    }
  }

  Future<void> _toggleMute() async {
    final ctrl = _controller;
    if (ctrl == null) return;
    Haptics.selectionClick();
    final next = !_muted;
    setState(() => _muted = next);
    await ctrl.setVolume(next ? 0.0 : 1.0);
    _armAutoHide();
  }

  Future<void> _pickRate() async {
    final ctrl = _controller;
    if (ctrl == null) return;
    _hideTimer?.cancel();
    final picked = await showFrostedChoices<double>(
      context,
      title: '播放倍速',
      choices: [
        for (final r in videoPlaybackRates)
          FrostedChoice(
            value: r,
            label: formatVideoRate(r),
            selected: (_rate - r).abs() < 0.01,
          ),
      ],
    );
    if (!mounted) return;
    if (picked != null) {
      setState(() => _rate = picked);
      await ctrl.setPlaybackSpeed(picked);
    }
    _armAutoHide();
  }

  void _startBoost() {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isPlaying) return;
    final target = videoLongPressBoostRate(_rate);
    Haptics.lightImpact();
    setState(() => _boostRate = target);
    unawaited(ctrl.setPlaybackSpeed(target));
  }

  void _endBoost() {
    if (_boostRate == null) return;
    setState(() => _boostRate = null);
    unawaited(_controller?.setPlaybackSpeed(_rate));
  }

  Future<void> _setFullscreen(bool enter) async {
    if (_fullscreen == enter) return;
    setState(() => _fullscreen = enter);
    if (!frostedIsDesktop) {
      if (enter) {
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
        await SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.immersiveSticky,
        );
      } else {
        await _restoreSystemChrome();
      }
    }
    _armAutoHide();
  }

  Future<void> _restoreSystemChrome() async {
    if (frostedIsDesktop) return;
    try {
      await SystemChrome.setPreferredOrientations(const []);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } on Object {
      // ignore on unsupported platforms / tests
    }
  }

  @override
  void dispose() {
    _initGen++;
    WidgetsBinding.instance.removeObserver(this);
    _hideTimer?.cancel();
    _pipSub?.cancel();
    _setScreenAwake(false);
    if (_brightnessModified) unawaited(NativeChannels.resetBrightness());
    if (_fullscreen) unawaited(_restoreSystemChrome());
    _controller?.removeListener(_onUpdate);
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _saveVideo() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final saved = await context
          .read<MediaSaver>()
          .saveVideoFromUrl(widget.videoUrl);
      if (mounted) {
        Haptics.lightImpact();
        showFrostedToast(context, MediaSaver.savedMessage(saved, '视频已保存到相册'));
      }
    } on Object catch (e) {
      if (mounted) {
        showFrostedToast(context, cleanError(e), level: BannerLevel.error);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _onCanvasDragStart(DragStartDetails d) {
    if (PredictiveBack.coordinator.fallbackInProgress ||
        PredictiveBack.coordinator.isPointInArmedEdgeStrip(
          d.globalPosition,
          MediaQuery.sizeOf(context),
          Directionality.of(context),
        )) {
      return;
    }
    final ctrl = _controller;
    if (ctrl == null || ctrl.value.duration <= Duration.zero) return;
    _hideTimer?.cancel();
    setState(() {
      _scrubbing = true;
      _gestureSeekBase = ctrl.value.position;
      _gestureSeekTarget = ctrl.value.position;
    });
  }

  void _onCanvasDragUpdate(DragUpdateDetails d, double viewportWidth) {
    if (!_scrubbing) return;
    if (PredictiveBack.coordinator.fallbackInProgress) {
      _cancelCanvasDrag();
      return;
    }
    final ctrl = _controller;
    final base = _gestureSeekBase;
    if (ctrl == null || base == null || viewportWidth <= 0) return;
    final totalMs = ctrl.value.duration.inMilliseconds;
    if (totalMs <= 0) return;
    // 横滑整屏对应约 90 秒（短视频则按总时长）。
    final spanMs = totalMs < 90000 ? totalMs : 90000;
    final deltaMs = (d.primaryDelta ?? 0) / viewportWidth * spanMs;
    final nextMs = ((_gestureSeekTarget ?? base).inMilliseconds + deltaMs)
        .round()
        .clamp(0, totalMs);
    setState(() => _gestureSeekTarget = Duration(milliseconds: nextMs));
  }

  void _cancelCanvasDrag() {
    if (!_scrubbing) return;
    setState(() {
      _scrubbing = false;
      _gestureSeekBase = null;
      _gestureSeekTarget = null;
    });
    _armAutoHide();
  }

  void _onCanvasDragEnd() {
    if (!_scrubbing) return;
    final target = _gestureSeekTarget;
    setState(() {
      _scrubbing = false;
      _gestureSeekBase = null;
      _gestureSeekTarget = null;
    });
    if (target != null) unawaited(_controller?.seekTo(target));
    _armAutoHide();
  }

  Future<void> _onVerticalDragStart(DragStartDetails d, double width) async {
    if (_inPipMode || frostedIsDesktop) return;
    final size = MediaQuery.sizeOf(context);
    // 避开左右 24dp 边缘手势区与预测性返回。
    if (d.globalPosition.dx < 24 || d.globalPosition.dx > size.width - 24) {
      return;
    }
    final isLeft = d.localPosition.dx < width / 2;
    _verticalDraggingLeft = isLeft;
    _verticalAccumDy = 0;
    final current = isLeft
        ? await NativeChannels.getBrightness()
        : await NativeChannels.getVolume();
    if (!mounted || _verticalDraggingLeft != isLeft) return;
    _verticalBaseValue = current;
    setState(() {
      _verticalHudLabel = isLeft ? '亮度' : '音量';
      _verticalHudValue = current;
    });
  }

  void _onVerticalDragUpdate(DragUpdateDetails d, double height) {
    final isLeft = _verticalDraggingLeft;
    if (isLeft == null || height <= 0) return;
    _verticalAccumDy -= d.primaryDelta ?? 0;
    final span = height * 0.6;
    final delta = span > 0 ? _verticalAccumDy / span : 0.0;
    if (isLeft) {
      final next = (_verticalBaseValue + delta).clamp(0.01, 1.0);
      _brightnessModified = true;
      unawaited(NativeChannels.setBrightness(next));
      setState(() {
        _verticalHudLabel = '亮度';
        _verticalHudValue = next;
      });
    } else {
      final next = (_verticalBaseValue + delta).clamp(0.0, 1.0);
      unawaited(NativeChannels.setVolume(next));
      setState(() {
        _verticalHudLabel = '音量';
        _verticalHudValue = next;
      });
    }
  }

  void _onVerticalDragEnd() {
    if (_verticalDraggingLeft == null) return;
    _verticalDraggingLeft = null;
    setState(() {
      _verticalHudLabel = null;
      _verticalHudValue = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = _controller;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom;
    final isPlaying = ctrl?.value.isPlaying ?? false;
    final duration = ctrl?.value.duration ?? Duration.zero;
    final position = _gestureSeekTarget ?? ctrl?.value.position ?? Duration.zero;

    return PopScope(
      canPop: !_fullscreen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _fullscreen) {
          unawaited(_setFullscreen(false));
        }
      },
      child: PrismScaffold(
        bar: const ZeroAppBar(),
        backgroundColor: const Color(0xFF000000),
        body: ColoredBox(
          color: const Color(0xFF000000),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (_loading)
                const FrostedLoading(label: '加载视频中...')
              else if (_error != null)
                Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    FrostedEmpty(
                      title: '视频播放失败',
                      message: _error,
                      icon: FrostedGlyphs.play,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: FilledButton(
                        onPressed: () => unawaited(_openExternally()),
                        child: const Text('用系统播放器打开'),
                      ),
                    ),
                  ],
                )
              else
                LayoutBuilder(
                  builder: (context, box) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _toggleControls,
                    onDoubleTap: () => unawaited(_togglePlayPause()),
                    onLongPressStart: (_) => _startBoost(),
                    onLongPressEnd: (_) => _endBoost(),
                    onLongPressCancel: _endBoost,
                    onHorizontalDragStart: _onCanvasDragStart,
                    onHorizontalDragUpdate: (d) =>
                        _onCanvasDragUpdate(d, box.maxWidth),
                    onHorizontalDragEnd: (_) => _onCanvasDragEnd(),
                    onHorizontalDragCancel: _cancelCanvasDrag,
                    onVerticalDragStart: (d) =>
                        unawaited(_onVerticalDragStart(d, box.maxWidth)),
                    onVerticalDragUpdate: (d) =>
                        _onVerticalDragUpdate(d, box.maxHeight),
                    onVerticalDragEnd: (_) => _onVerticalDragEnd(),
                    onVerticalDragCancel: _onVerticalDragEnd,
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: ctrl!.value.aspectRatio > 0
                            ? ctrl.value.aspectRatio
                            : 16 / 9,
                        child: VideoPlayer(ctrl),
                      ),
                    ),
                  ),
                ),

              // 长按倍速提示胶囊
              if (_boostRate != null)
                Positioned(
                  top: top + 58,
                  left: 0,
                  right: 0,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: const ShapeDecoration(
                        color: Color(0xAA000000),
                        shape: AppShape.full,
                      ),
                      child: Text(
                        '${formatVideoRate(_boostRate!)} 倍速播放中',
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(
                              color: const Color(0xFFFFFFFF),
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ),
                  ),
                ),

              // 横向滑动快进/快退时间预览浮窗
              if (_gestureSeekTarget != null)
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    decoration: ShapeDecoration(
                      color: const Color(0xBB000000),
                      shape: AppShape.all(context.corner(AppCorner.md)),
                    ),
                    child: Text(
                      '${_fmt(_gestureSeekTarget!)} / ${_fmt(duration)}',
                      style: AppTextStyle.headline
                          .of(context)
                          .toTabular
                          .copyWith(
                            color: const Color(0xFFFFFFFF),
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                ),

              // 左/右竖滑亮度与音量百分比 HUD
              if (_verticalHudLabel != null &&
                  _verticalHudValue != null &&
                  !_inPipMode)
                Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    decoration: ShapeDecoration(
                      color: const Color(0xBB000000),
                      shape: AppShape.all(context.corner(AppCorner.md)),
                    ),
                    child: Text(
                      '$_verticalHudLabel ${(_verticalHudValue! * 100).round()}%',
                      style: AppTextStyle.headline
                          .of(context)
                          .toTabular
                          .copyWith(
                            color: const Color(0xFFFFFFFF),
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                ),

              // 顶部浮层控制条（返回 / 标题 / 外部打开 / 画中画 / 保存）
              if (!_inPipMode)
              Positioned(
                left: 12,
                right: 12,
                top: top + 8,
                child: IgnorePointer(
                  ignoring: !_controlsVisible && !_loading && _error == null,
                  child: AnimatedOpacity(
                    opacity: (_controlsVisible || _loading || _error != null)
                        ? 1
                        : 0,
                    duration: context.disableAnimations
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    child: Row(
                      children: [
                        _OverlayIconPill(
                          glyph: Glyphs.chevronBack,
                          tooltip: _fullscreen ? '退出全屏' : '返回',
                          onPressed: () {
                            if (_fullscreen) {
                              unawaited(_setFullscreen(false));
                            } else {
                              Navigator.of(context).maybePop();
                            }
                          },
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTextStyle.subheadline
                                .of(context)
                                .copyWith(
                                  color: const Color(0xFFFFFFFF),
                                  fontWeight: FontWeight.w600,
                                ),
                          ),
                        ),
                        if (frostedIsDesktop) ...[
                          _OverlayIconPill(
                            glyph: FrostedGlyphs.openExternal,
                            tooltip: '用系统播放器打开',
                            onPressed: () => unawaited(_openExternally()),
                          ),
                          const SizedBox(width: 8),
                        ],
                        if (_pipSupported) ...[
                          _OverlayIconPill(
                            glyph: FrostedGlyphs.tablet,
                            tooltip: '画中画小窗',
                            onPressed: () => unawaited(_enterPip()),
                          ),
                          const SizedBox(width: 8),
                        ],
                        _OverlayIconPill(
                          glyph: FrostedGlyphs.download,
                          tooltip: '保存视频',
                          busy: _saving,
                          onPressed: _saving ? null : _saveVideo,
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // 底部浮层控制栏
              if (!_loading && _error == null && ctrl != null && !_inPipMode)
                Positioned(
                  left: 12,
                  right: 12,
                  bottom: bottom + 12,
                  child: IgnorePointer(
                    ignoring: !_controlsVisible,
                    child: AnimatedOpacity(
                      opacity: _controlsVisible ? 1 : 0,
                      duration: context.disableAnimations
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                        decoration: ShapeDecoration(
                          color: const Color(0x99000000),
                          shape: AppShape.all(context.corner(AppCorner.lg)),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            VideoSeekBar(
                              position: position,
                              duration: duration,
                              onSeek: (target) => unawaited(ctrl.seekTo(target)),
                              onScrubChanged: (active) {
                                setState(() => _scrubbing = active);
                                if (active) {
                                  _hideTimer?.cancel();
                                } else {
                                  _armAutoHide();
                                }
                              },
                            ),
                            Row(
                              children: [
                                PressScale(
                                  scale: 0.92,
                                  child: IconButton(
                                    key: const ValueKey('video-play-toggle'),
                                    onPressed: () =>
                                        unawaited(_togglePlayPause()),
                                    tooltip: isPlaying ? '暂停' : '播放',
                                    icon: GlyphIcon(
                                      isPlaying
                                          ? FrostedGlyphs.pause
                                          : FrostedGlyphs.play,
                                      size: 20,
                                      color: const Color(0xFFFFFFFF),
                                    ),
                                  ),
                                ),
                                Text(
                                  '${_fmt(position)} / ${_fmt(duration)}',
                                  style: AppTextStyle.caption1
                                      .of(context)
                                      .toTabular
                                      .copyWith(color: const Color(0xE6FFFFFF)),
                                ),
                                const Spacer(),
                                PressScale(
                                  scale: 0.92,
                                  child: FrostedTapSurface(
                                    key: const ValueKey('video-rate-button'),
                                    onPressed: () => unawaited(_pickRate()),
                                    pill: true,
                                    fill: const Color(0x33FFFFFF),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 4,
                                      ),
                                      child: Text(
                                        formatVideoRate(_rate),
                                        style: AppTextStyle.caption1
                                            .of(context)
                                            .toTabular
                                            .copyWith(
                                              color: const Color(0xFFFFFFFF),
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                PressScale(
                                  scale: 0.92,
                                  child: IconButton(
                                    key: const ValueKey('video-mute-button'),
                                    onPressed: () => unawaited(_toggleMute()),
                                    tooltip: _muted ? '取消静音' : '静音',
                                    icon: GlyphIcon(
                                      _muted
                                          ? FrostedGlyphs.volumeOff
                                          : FrostedGlyphs.volumeOn,
                                      size: 19,
                                      color: const Color(0xFFFFFFFF),
                                    ),
                                  ),
                                ),
                                PressScale(
                                  scale: 0.92,
                                  child: IconButton(
                                    key: const ValueKey(
                                      'video-fullscreen-button',
                                    ),
                                    onPressed: () =>
                                        unawaited(_setFullscreen(!_fullscreen)),
                                    tooltip: _fullscreen ? '退出全屏' : '全屏播放',
                                    icon: GlyphIcon(
                                      _fullscreen
                                          ? FrostedGlyphs.fullscreenExit
                                          : FrostedGlyphs.fullscreen,
                                      size: 19,
                                      color: const Color(0xFFFFFFFF),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _fmt(Duration d) {
    final total = d.inSeconds < 0 ? 0 : d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    final mm = m.toString().padLeft(h > 0 ? 2 : 1, '0');
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }
}

class _OverlayIconPill extends StatelessWidget {
  const _OverlayIconPill({
    required this.glyph,
    required this.tooltip,
    this.busy = false,
    this.onPressed,
  });

  final Glyph glyph;
  final String tooltip;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return PressScale(
      scale: 0.92,
      enabled: onPressed != null,
      child: Semantics(
        button: true,
        label: tooltip,
        child: FrostedTapSurface(
          onPressed: onPressed,
          pill: true,
          fill: const Color(0x66000000),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: busy
                ? const ActivityIndicator(size: 18, color: Color(0xFFFFFFFF))
                : GlyphIcon(
                    glyph,
                    size: 20,
                    color: const Color(0xFFFFFFFF),
                  ),
          ),
        ),
      ),
    );
  }
}
