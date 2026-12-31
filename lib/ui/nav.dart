import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' hide PredictiveBackHost;

import '../core/platform.dart';
import 'predictive_back.dart';

/// 侧滑返回在这台设备上默认是否开启。
///
/// 桌面默认关：鼠标左键横拖（比如拖选文字、拖着看长图）会被当成返回手势，
/// 一不小心就把页面划走了，返回交给左上角箭头 / 工具栏后退。
bool get _dragBackByDefault => !frostedIsDesktop;

Future<T?> pushPage<T>(
  BuildContext context,
  Widget page, {
  bool? dragBack,
  bool capped = true,
  bool avoidPlatformViewEffects = false,
}) {
  final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  final isM3 = context.isM3;
  Widget wrapPage(BuildContext routeContext) {
    final host = PredictiveBackHost(child: page);
    if (!capped) return host;
    final bg = Theme.of(routeContext).scaffoldBackgroundColor;
    return ContentColumn(
      backgroundColor: bg.a < 1.0 ? const Color(0x00000000) : bg,
      child: host,
    );
  }
  if (isM3) {
    return Navigator.of(context).push<T>(
      SharedAxisPageRoute<T>(
        builder: wrapPage,
        dragBackEnabled: dragBack ?? _dragBackByDefault,
        reduceMotion: reduceMotion,
        avoidPlatformViewEffects: avoidPlatformViewEffects,
      ),
    );
  }
  return Navigator.of(context).push<T>(
    _FrostedCardPageRoute<T>(
      builder: wrapPage,
      dragBackEnabled: dragBack ?? _dragBackByDefault,
      reduceMotion: reduceMotion,
      avoidPlatformViewEffects: avoidPlatformViewEffects,
    ),
  );
}

/// 详情类页面：宽屏进右栏，窄屏与改造前一样整页推入。
///
/// 已经在右栏里时一律推入右栏自己的 Navigator，这样「帖子 → 楼中楼 → 用户主页」
/// 的下钻留在右半边，不会盖住左边的列表。
///
/// [selection] 给列表用来标记当前选中的是哪一项。
Future<T?> openDetail<T>(
  BuildContext context,
  Widget page, {
  Object? selection,
  bool? dragBack,
}) {
  final resolved = dragBack ?? _dragBackByDefault;
  final pane = DetailPaneScope.maybeOf(context);
  if (pane == null) {
    return pushPage<T>(context, page, dragBack: resolved);
  }
  if (pane.owns(context)) {
    final reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final host = PredictiveBackHost(child: page);
    return Navigator.of(context).push<T>(
      context.isM3
          ? SharedAxisPageRoute<T>(
              builder: (_) => host,
              dragBackEnabled: resolved,
              reduceMotion: reduceMotion,
            )
          : _FrostedCardPageRoute<T>(
              builder: (_) => host,
              dragBackEnabled: resolved,
              reduceMotion: reduceMotion,
            ),
    );
  }
  if (context.canShowTwoPane) {
    pane.show((_) => page, selection: selection);
    return Future<T?>.value();
  }
  return pushPage<T>(context, page, dragBack: resolved);
}

/// 轻量半透明看图路由：淡入 + 轻缩放，配合看图器下拉跟手关闭实时透出底层页面。
Future<T?> pushLightboxPage<T>(BuildContext context, Widget page) {
  final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  late final _FrostedLightboxRoute<T> route;
  route = _FrostedLightboxRoute<T>(
    opaque: false,
    barrierColor: null,
    reduceMotion: disableAnim,
    transitionDuration: disableAnim
        ? Duration.zero
        : const Duration(milliseconds: 220),
    reverseTransitionDuration: disableAnim
        ? Duration.zero
        : const Duration(milliseconds: 190),
    pageBuilder: (_, _, _) => PredictiveBackHost(child: page),
    transitionsBuilder: (context, animation, _, child) {
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        return child;
      }
      return AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, inner) {
          final raw = animation.value.clamp(0.0, 1.0);
          final t = (route.predictiveInProgress || route.linearClose)
              ? raw
              : (animation.status == AnimationStatus.reverse
                    ? Curves.easeInCubic.transform(raw)
                    : Curves.easeOutCubic.transform(raw));
          final scale = 0.94 + 0.06 * t;
          return Opacity(
            opacity: t,
            child: Transform.scale(scale: scale, child: inner),
          );
        },
      );
    },
  );
  return Navigator.of(context).push<T>(route);
}

Future<T?> openDialog<T>(BuildContext context, Widget child) =>
    showFloatingDialog<T>(context: context, child: child);

/// 覆写预测性返回的提交 / 取消收尾：
///
/// Flutter 默认的 [TransitionRoute.handleCommitBackGesture] 会在 `navigator.pop()`
/// 后强行调用 `controller.reverse(from: 1.0)`，既把已滑出的卡片跳回起点，又把
/// [CardRouteMixin.didPop] 的 300ms 弹簧替换成 ~550ms 线性匀速退场；
/// 取消手势时的 `controller.forward()` 同样走线性长时长。这里直接沿用
/// [CardRouteMixin.settleTo] 的弹簧从当前进度收尾。
class _FrostedCardPageRoute<T> extends CardPageRoute<T> {
  _FrostedCardPageRoute({
    required super.builder,
    super.dragBackEnabled,
    super.reduceMotion,
    super.avoidPlatformViewEffects,
  });

  @override
  void handleCommitBackGesture() {
    if (isCurrent) {
      navigator?.pop();
    }
    navigator?.didStopUserGesture();
  }

  @override
  void handleCancelBackGesture() {
    final ctrl = controller;
    if (isCurrent && ctrl != null && !ctrl.isCompleted) {
      settleTo(1);
    }
    navigator?.didStopUserGesture();
  }
}

/// 看图器路由：接入 [PredictiveBackMotion]，在系统或国产 ROM 边缘兜底触发
/// 预测性返回时 1:1 缩放淡出跟手，提交直接从当前进度收尾不回跳，消除看图页
/// 右缘返回无目标可接管的死区。
class _FrostedLightboxRoute<T> extends PageRouteBuilder<T>
    with PredictiveBackMotion<T> {
  _FrostedLightboxRoute({
    required super.pageBuilder,
    required super.transitionsBuilder,
    super.transitionDuration,
    super.reverseTransitionDuration,
    super.opaque,
    super.barrierColor,
    this.reduceMotion = false,
  });

  final bool reduceMotion;
  bool _linearClose = false;

  /// 预测性返回提交后继续按线性进度收尾，避免松手瞬间切到 `easeInCubic` 掉帧闪暗。
  bool get linearClose => _linearClose;

  @override
  bool get predictiveReduceMotion => reduceMotion;

  @override
  void predictiveCommit(PredictiveBackSample sample) {
    _linearClose = true;
    super.predictiveCommit(sample);
  }
}
