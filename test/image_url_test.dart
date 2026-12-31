import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tieba_frosted/core/image_url.dart';
import 'package:tieba_frosted/data/image_cache.dart';
import 'package:tieba_frosted/data/media_saver.dart';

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

void main() {
  group('动图地址选取', () {
    test('looksAnimatedImageUrl 识别 .gif 与 format=gif 并排除 first_gif=1', () {
      expect(looksAnimatedImageUrl('https://x/a.GIF'), isTrue);
      expect(looksAnimatedImageUrl('https://x/a?format=gif'), isTrue);
      expect(
        looksAnimatedImageUrl('https://c.tieba.baidu.com/c/p/img?src=a.gif&first_gif=1'),
        isFalse,
      );
      expect(isStaticGifPreviewUrl('https://x/img?first_gif=1&q=60'), isTrue);
      expect(isStaticGifPreviewUrl('https://x/img?first_gif=10'), isFalse);
      expect(isStaticGifPreviewUrl('https://x/img?first_gif=0'), isFalse);
      expect(looksAnimatedImageUrl('https://x/a.jpg'), isFalse);
      expect(looksAnimatedImageUrl(''), isFalse);
    });

    test('pickImageUrl 避开 first_gif=1 静态首帧', () {
      expect(
        pickImageUrl([
          'https://c.tieba.baidu.com/c/p/img?src=a.gif&first_gif=1',
          'https://tiebapic.baidu.com/forum/pic/item/a.jpg',
        ]),
        'https://tiebapic.baidu.com/forum/pic/item/a.jpg',
      );
      expect(
        pickImageUrl([
          'https://c.tieba.baidu.com/c/p/img?src=a.jpg&first_gif=1',
          'https://c.tieba.baidu.com/c/p/img?src=a.jpg&first_gif=0',
        ]),
        'https://c.tieba.baidu.com/c/p/img?src=a.jpg&first_gif=0',
      );
    });

    test('matchAnimatedOrigin 在原图带 first_gif=1 时改取非首帧地址', () {
      expect(
        matchAnimatedOrigin(
          display: 'https://tiebapic.baidu.com/forum/pic/item/a.jpg',
          origin: 'https://c.tieba.baidu.com/c/p/img?src=a.jpg&first_gif=1',
          candidates: const [
            'https://c.tieba.baidu.com/c/p/img?src=a.jpg&first_gif=1',
            'https://tiebapic.baidu.com/forum/pic/item/a.jpg',
          ],
        ),
        'https://tiebapic.baidu.com/forum/pic/item/a.jpg',
      );
    });

    test('pickImageUrl 动图优先于排在前面的静态首帧', () {
      expect(
        pickImageUrl([
          'https://x/big_static.webp',
          'https://x/anim.gif',
          'https://x/src.jpg',
        ]),
        'https://x/anim.gif',
      );
      // 没有动图时保持原顺序的「第一个非空」。
      expect(
        pickImageUrl(['', 'https://x/big.jpg', 'https://x/src.jpg']),
        'https://x/big.jpg',
      );
      expect(pickImageUrl(['', '']), '');
    });

    test('matchAnimatedOrigin 让原图跟着动图走', () {
      expect(
        matchAnimatedOrigin(
          display: 'https://x/anim.gif',
          origin: 'https://x/static.jpg',
          candidates: ['https://x/anim.gif', 'https://x/static.jpg'],
        ),
        'https://x/anim.gif',
      );
      expect(
        matchAnimatedOrigin(
          display: 'https://x/static.jpg',
          origin: 'https://x/origin.jpg',
          candidates: ['https://x/anim.gif'],
        ),
        'https://x/origin.jpg',
      );
      expect(
        matchAnimatedOrigin(
          display: 'https://x/anim.gif',
          origin: 'https://x/origin.gif',
          candidates: [],
        ),
        'https://x/origin.gif',
      );
    });

    test('识别贴吧线上 .jpg 壳动图（w%3D1920%3Bq%3D100）并避开 g%3D0 静态首帧', () {
      const gifBigPic =
          'https://tiebapic.baidu.com/forum/w%3D980%3Bq%3D80%3Bg%3D0/sign=aaa/hash.jpg?tbpicau=1';
      const gifDynamicPic =
          'https://tiebapic.baidu.com/forum/wh%3D960%2C551%3Bq%3D80%3Bg%3D0/sign=bbb/hash.jpg?tbpicau=1';
      const gifSrcPic =
          'https://tiebapic.baidu.com/forum/w%3D1920%3Bq%3D100/sign=ccc/hash.jpg?tbpicau=1';
      const gifOriginPic =
          'https://tiebapic.baidu.com/forum/pic/item/hash.jpg?tbpicau=1';
      const gifDecodedSrc =
          'https://tiebapic.baidu.com/forum/w=1920;q=100/sign=ccc/hash.jpg';

      expect(isTiebaStaticFirstFrameUrl(gifBigPic), isTrue);
      expect(isTiebaStaticFirstFrameUrl(gifDynamicPic), isTrue);
      expect(isTiebaStaticFirstFrameUrl(gifSrcPic), isFalse);
      expect(isLikelyTiebaAnimatedUrl(gifSrcPic), isTrue);
      expect(isLikelyTiebaAnimatedUrl(gifDecodedSrc), isTrue);
      expect(isLikelyTiebaAnimatedUrl(gifBigPic), isFalse);
      expect(
        isLikelyTiebaAnimatedUrl(
          'https://tiebapic.baidu.com/forum/w%3D1920%3Bq%3D100%3Bg%3D0/sign=x/h.jpg',
        ),
        isFalse,
      );
      expect(
        isLikelyTiebaAnimatedUrl(
          'https://tiebapic.baidu.com/forum/w%3D960%3Bq%3D100/sign=ddd/static.jpg',
        ),
        isFalse,
      );

      // Media 下发顺序 [bigPic, srcPic, dynamicPic, originPic]：选中 w=1920;q=100，原图保留 pic/item
      final display = pickImageUrl([
        gifBigPic,
        gifSrcPic,
        gifDynamicPic,
        gifOriginPic,
      ]);
      expect(display, gifSrcPic);
      expect(
        matchAnimatedOrigin(
          display: display,
          origin: gifOriginPic,
          candidates: const [gifDynamicPic, gifOriginPic, gifBigPic, gifSrcPic],
        ),
        gifOriginPic,
      );
      // originPic 缺失退回 g%3D0 的 bigPic 时，原图必须跟着落回真动图地址
      expect(
        matchAnimatedOrigin(
          display: display,
          origin: gifBigPic,
          candidates: const [gifDynamicPic, gifBigPic, gifSrcPic],
        ),
        gifSrcPic,
      );

      // 普通静态图：bigPic 带 g%3D0 但 srcPic 只是 w%3D960%3Bq%3D100，必须保留缩略图不放大流量
      const staticBigPic =
          'https://tiebapic.baidu.com/forum/w%3D980%3Bq%3D80%3Bg%3D0/sign=e/static.jpg';
      const staticSrcPic =
          'https://tiebapic.baidu.com/forum/w%3D960%3Bq%3D100/sign=f/static.jpg';
      const staticOriginPic =
          'https://tiebapic.baidu.com/forum/pic/item/static.jpg';
      expect(
        pickImageUrl([staticBigPic, staticSrcPic, staticBigPic, staticOriginPic]),
        staticBigPic,
      );
      // PbContent 下发：cdnSrcActive 无 g=0 却是静态 JPEG，bigCdnSrc(w=1920;q=100) 必须胜出
      expect(
        pickImageUrl([
          'https://tiebapic.baidu.com/forum/w%3D720%3Bq%3D60/sign=act/hash.jpg',
          gifBigPic,
          gifSrcPic,
          gifOriginPic,
        ]),
        gifSrcPic,
      );
    });
  });

  group('isAnimatedImageBytes', () {
    test('GIF 文件头（不论 URL 后缀）', () {
      expect(
        isAnimatedImageBytes(Uint8List.fromList('GIF89a'.codeUnits)),
        isTrue,
      );
      expect(
        isAnimatedImageBytes(Uint8List.fromList('GIF87a'.codeUnits)),
        isTrue,
      );
      expect(
        isAnimatedImageBytes(Uint8List.fromList('GIF89'.codeUnits)),
        isFalse,
      );
    });

    test('PNG 静态与 APNG 区分', () {
      // 真实的最小静态 PNG（1x1）
      final png = Uint8List.fromList(const [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53,
        0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41,
        0x54, 0x08, 0xD7, 0x63, 0xF8, 0xCF, 0xC0, 0x00,
        0x00, 0x03, 0x01, 0x01, 0x00, 0x18, 0xDD, 0x8D,
        0xB0, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
        0x44, 0xAE, 0x42, 0x60, 0x82,
      ]);
      expect(isAnimatedImageBytes(png), isFalse);

      // 把 IHDR 之后插入一个空的 acTL chunk
      final apng = BytesBuilder()
        ..add(png.sublist(0, 33))
        ..add([0x00, 0x00, 0x00, 0x08])
        ..add('acTL'.codeUnits)
        ..add(List.filled(8, 0))
        ..add(List.filled(4, 0))
        ..add(png.sublist(33));
      expect(isAnimatedImageBytes(apng.toBytes()), isTrue);
    });

    test('WebP 静态与动画区分', () {
      Uint8List riff(List<(String, List<int>)> chunks) {
        final payload = BytesBuilder();
        for (final (fourcc, data) in chunks) {
          payload.add(fourcc.codeUnits);
          final len = data.length;
          payload.add([
            len & 0xFF,
            (len >> 8) & 0xFF,
            (len >> 16) & 0xFF,
            (len >> 24) & 0xFF,
          ]);
          payload.add(data);
          if (len.isOdd) payload.addByte(0);
        }
        final body = <int>[...'WEBP'.codeUnits, ...payload.toBytes()];
        final len = body.length;
        return Uint8List.fromList([
          ...'RIFF'.codeUnits,
          len & 0xFF,
          (len >> 8) & 0xFF,
          (len >> 16) & 0xFF,
          (len >> 24) & 0xFF,
          ...body,
        ]);
      }

      final staticWebp = riff([
        ('VP8 ', [1, 2, 3, 4]),
      ]);
      expect(isAnimatedImageBytes(staticWebp), isFalse);
      final animWebp = riff([
        ('VP8X', List.filled(10, 0)),
        ('ANIM', [0, 0, 0, 0, 0, 0]),
      ]);
      expect(isAnimatedImageBytes(animWebp), isTrue);
    });
  });

  group('detectImageExtension 与保存后缀修正（issue #38-2）', () {
    test('按文件头魔数识别常见图片格式', () {
      expect(
        detectImageExtension(Uint8List.fromList('GIF89a'.codeUnits)),
        'gif',
      );
      expect(
        detectImageExtension(
          Uint8List.fromList(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]),
        ),
        'png',
      );
      expect(
        detectImageExtension(
          Uint8List.fromList(const [
            0x52, 0x49, 0x46, 0x46, 0x04, 0x00, 0x00, 0x00,
            0x57, 0x45, 0x42, 0x50,
          ]),
        ),
        'webp',
      );
      expect(
        detectImageExtension(Uint8List.fromList(const [0xFF, 0xD8, 0xFF, 0xE0])),
        'jpg',
      );
      expect(
        detectImageExtension(Uint8List.fromList(const [0x01, 0x02, 0x03])),
        isNull,
      );
    });

    test('saveImageFromUrl 对 .jpg 壳 GIF 按真实格式保存为 .gif', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);

      const channel = MethodChannel('frosted/media');
      String? savedName;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'saveImage') {
              savedName = (call.arguments as Map)['name'] as String?;
              return 'content://media/external/images/media/1';
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final gifBytes = Uint8List.fromList('GIF89a\x01\x00\x01\x00\x00\x00\x00;'.codeUnits);
      final dio = Dio()..httpClientAdapter = _BytesAdapter(gifBytes);
      TiebaImageCache.instance.configure(dio: dio);

      final saver = MediaSaver(dio);
      await saver.saveImageFromUrl('https://tiebapic.baidu.com/forum/pic/item/fake.jpg');
      expect(savedName, isNotNull);
      expect(savedName, endsWith('.gif'));
    });
  });
}
