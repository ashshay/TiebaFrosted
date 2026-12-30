import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tieba_frosted/data/image_cache.dart';
import 'package:tieba_frosted/ui/widgets/remote_image.dart';

class _PendingAdapter implements HttpClientAdapter {
  final Completer<ResponseBody> _gate = Completer<ResponseBody>();

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => _gate.future;

  @override
  void close({bool force = false}) {}
}

class _BytesAdapter implements HttpClientAdapter {
  _BytesAdapter(this.bytes);

  final Uint8List bytes;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromBytes(bytes, 200);

  @override
  void close({bool force = false}) {}
}

/// 177 字节、三帧、循环播放的最小 GIF（复用 image_cache_test.dart 同款夹具）。
final Uint8List _threeFrameGif = base64Decode(
  'R0lGODlhCAAIAIEAAP8AAAAAAAAAAAAAACH/C05FVFNDQVBFMi4wAwEAAAAh+QQACAAAACwAAAAACAAI'
  'AAAIDwABCBxIsKDBgwgTKkwYEAAh+QQBCAABACwAAAAACAAIAIEAAP8AAAAAAAAAAAAIDwABCBxI'
  'sKDBgwgTKkwYEAAh+QQBCAABACwAAAAACAAIAIEA/wAAAAAAAAAAAAAIDwABCBxIsKDBgwgTKkwY'
  'EAA7',
);

void main() {
  testWidgets('disableAnimations 开启时 RemoteImage 仍允许动图播放且关闭淡入（issue #38-2）', (
    tester,
  ) async {
    TiebaImageCache.instance.configure(
      dio: Dio()..httpClientAdapter = _BytesAdapter(_threeFrameGif),
    );
    // 预热字节缓存（必须在任何 pending 夹具污染单例 _dirFuture 之前，且在 runAsync 完成）。
    await tester.runAsync(
      () => TiebaImageCache.instance.getBytes('https://example.com/anim_test.gif'),
    );

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: RemoteImage(
            url: 'https://example.com/anim_test.gif',
            fit: BoxFit.contain,
            resizeCache: false,
            transparentPlaceholder: true,
            fadeIn: true,
          ),
        ),
      ),
    );

    final imageFinder = find.byType(Image);
    final imageElement = tester.element(imageFinder);
    expect(
      MediaQuery.disableAnimationsOf(tester.element(find.byType(RemoteImage))),
      isTrue,
      reason: '外层上下文仍保持 disableAnimations=true',
    );
    expect(
      MediaQuery.disableAnimationsOf(imageElement),
      isFalse,
      reason: '内层 Image 必须解除 disableAnimations 才能继续播放动图帧',
    );

    final image = tester.widget<Image>(imageFinder);
    const frameChild = SizedBox(key: ValueKey('decoded-frame'));
    expect(
      image.frameBuilder!(imageElement, frameChild, 0, false),
      same(frameChild),
      reason: '外层 disableAnimations=true 时图片淡入 UI 过渡仍应关闭',
    );

    // 验证实际多帧 GIF 解码后确实继续推进（而不是被冻在第 0 帧）。
    final seenFrames = <ui.Image>{};
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump(const Duration(milliseconds: 40));
      final raw = tester.widgetList<RawImage>(find.byType(RawImage));
      if (raw.isNotEmpty && raw.first.image != null) {
        seenFrames.add(raw.first.image!);
      }
      if (seenFrames.length >= 2) break;
    }
    expect(
      seenFrames.length,
      greaterThanOrEqualTo(2),
      reason: '三帧 GIF 在 disableAnimations=true 下应继续切帧',
    );
  });

  testWidgets('disableAnimations 开启时 TiebaEmoticonImage 也允许动图播放', (
    tester,
  ) async {
    TiebaImageCache.instance.configure(
      dio: Dio()..httpClientAdapter = _PendingAdapter(),
    );

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: TiebaEmoticonImage(
            url: 'https://example.com/emo.gif',
            size: 20,
            fallbackName: '滑稽',
            fallbackStyle: TextStyle(fontSize: 14),
          ),
        ),
      ),
    );

    expect(MediaQuery.disableAnimationsOf(tester.element(find.byType(Image))), isFalse);
  });

  testWidgets('RemoteImage 在换图等待新帧期间保留 gaplessPlayback 的旧帧', (tester) async {
    TiebaImageCache.instance.configure(
      dio: Dio()..httpClientAdapter = _PendingAdapter(),
    );

    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: RemoteImage(
          url: 'https://example.com/thumb.png',
          fit: BoxFit.contain,
          resizeCache: false,
          transparentPlaceholder: true,
          fadeIn: false,
        ),
      ),
    );

    final image = tester.widget<Image>(find.byType(Image));
    const oldFrame = SizedBox(key: ValueKey('old-frame'));
    // frame == null 时新图还没解出第一帧；旧帧必须继续作为占位子节点被画出来，
    // 不能被透明占位顶掉（看图页双击放大换原图时那就是闪一下黑）。
    final built = image.frameBuilder!(
      tester.element(find.byType(Image)),
      oldFrame,
      null,
      false,
    );
    expect(built, isA<ColoredBox>());
    expect((built as ColoredBox).child, same(oldFrame));
  });
}
