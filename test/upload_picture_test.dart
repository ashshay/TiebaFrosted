import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tieba_frosted/core/device.dart';
import 'package:tieba_frosted/data/api.dart';
import 'package:tieba_frosted/data/models.dart';

/// 官方 `/c/s/uploadPicture` 的真实返回（TiebaLite `UploadPictureResultBean` 同款）：
/// 驼峰 `picId` + `picInfo.originPic.{width,height}`。
const _officialBody =
    '{"error_code":"0","error_msg":"","resourceId":"9f2c512000","chunkNo":"1",'
    '"picId":"tb.1.5f2c","picInfo":{'
    '"originPic":{"width":"1200","height":"1600","type":"3",'
    '"picUrl":"http://imgsrc.baidu.com/forum/pic/item/x.jpg"},'
    '"bigPic":{"width":"960","height":"1280"},'
    '"smallPic":{"width":"240","height":"320"}}}';

class _UploadAdapter implements HttpClientAdapter {
  _UploadAdapter(this.body, {this.statusCode = 200});

  final String body;
  final int statusCode;

  /// 最近一次请求的 multipart 原文，用来断言上传参数。
  String captured = '';
  Map<String, dynamic> capturedHeaders = const {};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    capturedHeaders = Map<String, dynamic>.of(options.headers);
    final bytes = <int>[];
    if (requestStream != null) {
      await for (final chunk in requestStream) {
        bytes.addAll(chunk);
      }
    }
    // 文本部分按 UTF-8 写，解码同样用 UTF-8，中文吧名才读得出来。
    captured = utf8.decode(bytes, allowMalformed: true);
    return ResponseBody.fromString(
      body,
      statusCode,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

TiebaApi _api(_UploadAdapter adapter) => TiebaApi(
  device: TiebaDevice.ephemeral(),
  dio: Dio(
    BaseOptions(validateStatus: (status) => status != null && status < 500),
  )..httpClientAdapter = adapter,
  credentialProvider: () => (
    bduss: '',
    stoken: '',
    tbs: '',
    uid: '',
    zid: '',
    webCookie: '',
  ),
);

void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('tf_upload_'));
  tearDown(() {
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  File imageFile() {
    final file = File('${tmp.path}/a.jpg');
    file.writeAsBytesSync(List<int>.filled(64, 7));
    return file;
  }

  test('官方驼峰字段解析出 picId 与 originPic 尺寸，拼出可用的 #(pic,...) 标签', () async {
    final adapter = _UploadAdapter(_officialBody);
    final result = await _api(
      adapter,
    ).uploadPicture(file: imageFile(), forumName: '原神', width: 1200, height: 1600);

    expect(result.picId, 'tb.1.5f2c');
    expect(result.width, 1200);
    expect(result.height, 1600);
    expect(result.insertTag, '#(pic,tb.1.5f2c,1200,1600)');
  });

  test('上传请求带的是真实宽高与 chunk 分片', () async {
    final adapter = _UploadAdapter(_officialBody);
    await _api(
      adapter,
    ).uploadPicture(file: imageFile(), forumName: '原神', width: 1200, height: 1600);

    expect(adapter.captured, contains('name="width"\r\n\r\n1200'));
    expect(adapter.captured, contains('name="height"\r\n\r\n1600'));
    expect(adapter.captured, contains('name="forum_name"\r\n\r\n原神'));
    expect(adapter.captured, contains('name="chunk"; filename="file"'));
  });

  test('老接口的 pic_id / origin_pic 也认', () async {
    final adapter = _UploadAdapter(
      '{"error_code":"0","pic_id":"legacy-1",'
      '"origin_pic":{"width":"800","height":"600"}}',
    );
    final result = await _api(
      adapter,
    ).uploadPicture(file: imageFile(), forumName: '原神');

    expect(result.picId, 'legacy-1');
    expect(result.width, 800);
    expect(result.height, 600);
    expect(result.insertTag, '#(pic,legacy-1,800,600)');
  });

  test('响应里没有任何 picId 时明确报错，不吞成空标签', () async {
    final adapter = _UploadAdapter('{"error_code":"0","error_msg":""}');
    await expectLater(
      _api(adapter).uploadPicture(file: imageFile(), forumName: '原神'),
      throwsA(isA<TiebaApiException>()),
    );
  });

  test('对齐 TiebaLite：resourceId 使用大写 MD5 且附带官方设备头', () async {
    final file = imageFile();
    final expectedMd5 = md5.convert(file.readAsBytesSync()).toString().toUpperCase();
    final adapter = _UploadAdapter(_officialBody);
    await _api(adapter).uploadPicture(file: file, forumName: '');

    expect(
      adapter.captured,
      contains('name="resourceId"\r\n\r\n${expectedMd5}512000'),
    );
    expect(adapter.captured, isNot(contains('name="forum_name"')));
    expect(adapter.captured, isNot(contains('name="small_flow_fname"')));
    expect(adapter.capturedHeaders['cuid'], isNotEmpty);
    expect(adapter.capturedHeaders['cuid_galaxy2'], isNotEmpty);
    expect(adapter.capturedHeaders.containsKey('cuid_gid'), isTrue);
    expect(adapter.capturedHeaders['c3_aid'], isNotEmpty);
    expect(adapter.capturedHeaders['client_logid'], isNotEmpty);
  });

  test('originPic 宽高为 0 时退回调用方传入的真实宽高，支持 data 包裹', () async {
    final adapter = _UploadAdapter(
      '{"error_code":"0","data":{"picId":"tb.1.d","picInfo":{'
      '"originPic":{"width":"0","height":"0","picUrl":"http://x/y.jpg"}}}}',
    );
    final result = await _api(
      adapter,
    ).uploadPicture(file: imageFile(), forumName: '原神', width: 900, height: 1200);

    expect(result.picId, 'tb.1.d');
    expect(result.width, 900);
    expect(result.height, 1200);
    expect(result.insertTag, '#(pic,tb.1.d,900,1200)');
  });

  test('空文件、超限文件与 HTTP 413 给出明确错误', () async {
    final empty = File('${tmp.path}/empty.jpg')..writeAsBytesSync(const []);
    await expectLater(
      _api(_UploadAdapter(_officialBody)).uploadPicture(file: empty, forumName: '原神'),
      throwsA(isA<TiebaApiException>()),
    );

    final tooBig = File('${tmp.path}/big.jpg')
      ..writeAsBytesSync(Uint8List(TiebaApi.maxUploadImageBytes + 1));
    await expectLater(
      _api(_UploadAdapter(_officialBody)).uploadPicture(file: tooBig, forumName: '原神'),
      throwsA(isA<TiebaApiException>()),
    );

    final adapter413 = _UploadAdapter('<html>413</html>', statusCode: 413);
    await expectLater(
      _api(adapter413).uploadPicture(file: imageFile(), forumName: '原神'),
      throwsA(
        isA<TiebaApiException>().having((e) => e.code, 'code', 413),
      ),
    );
  });
}
