import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tieba_frosted/core/device.dart';
import 'package:tieba_frosted/core/proto_wire.dart';
import 'package:tieba_frosted/data/local_db.dart';
import 'package:tieba_frosted/data/models.dart';
import 'package:tieba_frosted/data/proto_codec.dart';
import 'package:tieba_frosted/data/settings.dart';
import 'package:tieba_frosted/data/sticker_store.dart';

TiebaDevice _device() => TiebaDevice(
  uuid: 'u-1',
  androidId: '0123456789abcdef',
  firstInstallTime: 1700000000000,
  lastUpdateTime: 1700000000000,
  activeTimestamp: 1700000000000,
);

void main() {
  group('M4 风控验证码编解码', () {
    test('encodeAddPostRequest / encodeAddThreadRequest 写入 vcode 字段 13/14/15', () {
      final postBytes = TiebaProtoCodec.encodeAddPostRequest(
        device: _device(),
        forumId: 100,
        forumName: '测试',
        threadId: 200,
        content: '你好',
        tbs: 'tbs123',
        bduss: 'bd',
        stoken: 'st',
        vcode: 'ABCD',
        vcodeMd5: 'md5hash',
        vcodeType: '1',
      );

      final outerTags = <int, String>{};
      ProtoReader(postBytes).forEachField((tag, wire, r) {
        if (tag == 1 && wire == WireType.lengthDelimited) {
          r.readSubReader().forEachField((ft, fw, fr) {
            if (fw == WireType.lengthDelimited && (ft == 13 || ft == 14 || ft == 15)) {
              outerTags[ft] = fr.readString();
              return true;
            }
            return false;
          });
          return true;
        }
        return false;
      });
      expect(outerTags[13], 'ABCD');
      expect(outerTags[14], 'md5hash');
      expect(outerTags[15], '1');

      final threadBytes = TiebaProtoCodec.encodeAddThreadRequest(
        device: _device(),
        forumId: 100,
        forumName: '测试',
        title: '标题',
        content: '内容',
        tbs: 'tbs123',
        bduss: 'bd',
        stoken: 'st',
        vcode: 'WXYZ',
        vcodeMd5: 'tmd5',
        vcodeType: '4',
      );
      final threadTags = <int, String>{};
      ProtoReader(threadBytes).forEachField((tag, wire, r) {
        if (tag == 1 && wire == WireType.lengthDelimited) {
          r.readSubReader().forEachField((ft, fw, fr) {
            if (fw == WireType.lengthDelimited && (ft == 13 || ft == 14 || ft == 15)) {
              threadTags[ft] = fr.readString();
              return true;
            }
            return false;
          });
          return true;
        }
        return false;
      });
      expect(threadTags[13], 'WXYZ');
      expect(threadTags[14], 'tmd5');
      expect(threadTags[15], '4');
    });

    test('parseAddResponseForCaptcha 解析 PostAntiInfo (tag 14) 与非零错误信封', () {
      final antiInfo = ProtoWriter()
        ..writeString(3, '1')
        ..writeString(4, 'md5-post-anti')
        ..writeString(6, '1')
        ..writeString(12, 'https://tieba.baidu.com/vcode.png');
      final data = ProtoWriter()..writeMessage(14, antiInfo.toBytes());
      final err = ProtoWriter()
        ..writeInt32(1, 5)
        ..writeString(3, '请输入验证码');
      final envelope = ProtoWriter()
        ..writeMessage(1, err.toBytes())
        ..writeMessage(2, data.toBytes());

      final challenge = TiebaProtoCodec.parseAddResponseForCaptcha(
        envelope.toBytes(),
      );
      expect(challenge, isNotNull);
      expect(challenge!.vcodeMd5, 'md5-post-anti');
      expect(challenge.vcodePicUrl, 'https://tieba.baidu.com/vcode.png');
      expect(challenge.message, '请输入验证码');
      expect(challenge.isSliderCaptcha, isFalse);
    });

    test('parseAddResponseForCaptcha 解析 VcodeInfo (tag 17) 滑块挑战', () {
      final extra = ProtoWriter()
        ..writeString(2, 'slide.png')
        ..writeString(3, 'https://captcha.baidu.com/verify');
      final vcodeInfo = ProtoWriter()
        ..writeString(1, 'md5-slide')
        ..writeString(3, '4')
        ..writeMessage(4, extra.toBytes());
      final data = ProtoWriter()..writeMessage(17, vcodeInfo.toBytes());
      final envelope = ProtoWriter()..writeMessage(2, data.toBytes());

      final challenge = TiebaProtoCodec.parseAddResponseForCaptcha(
        envelope.toBytes(),
      );
      expect(challenge, isNotNull);
      expect(challenge!.isSliderCaptcha, isTrue);
      expect(challenge.displayUrl, 'https://captcha.baidu.com/verify');
    });

    test('parseAddResponseForCaptcha 无验证码且错误码非零时抛出 TiebaApiException', () {
      final err = ProtoWriter()
        ..writeInt32(1, 220034)
        ..writeString(3, '发言过于频繁');
      final envelope = ProtoWriter()..writeMessage(1, err.toBytes());

      expect(
        () => TiebaProtoCodec.parseAddResponseForCaptcha(envelope.toBytes()),
        throwsA(isA<TiebaApiException>()),
      );
    });
  });

  group('M4 吧务身份精准解码', () {
    test('decodePbPageResponse 解码 tag 1 currentUser.isBawu', () {
      final user = ProtoWriter()
        ..writeInt64(2, 999)
        ..writeString(3, 'admin_user')
        ..writeInt32(25, 1)
        ..writeString(26, 'manager');
      final data = ProtoWriter()..writeMessage(1, user.toBytes());
      final envelope = ProtoWriter()..writeMessage(2, data.toBytes());

      final res = TiebaProtoCodec.decodePbPageResponse(envelope.toBytes());
      expect(res.currentUser, isNotNull);
      expect(res.currentUser!.id, 999);
      expect(res.currentUser!.isBawu, isTrue);
      expect(res.currentUser!.bawuType, 'manager');
    });

    test('decodeFrsPageResponse 解码 tag 1 currentUser 与 ForumInfo.managers (tag 17)', () {
      final user = ProtoWriter()
        ..writeInt64(2, 777)
        ..writeInt32(25, 1);
      final manager1 = ProtoWriter()
        ..writeInt64(1, 1001)
        ..writeString(2, 'bm1');
      final manager2 = ProtoWriter()
        ..writeInt64(1, 1002)
        ..writeString(2, 'bm2');
      final forum = ProtoWriter()
        ..writeInt64(1, 555)
        ..writeString(2, '测试')
        ..writeMessage(17, manager1.toBytes())
        ..writeMessage(17, manager2.toBytes());
      final data = ProtoWriter()
        ..writeMessage(1, user.toBytes())
        ..writeMessage(2, forum.toBytes());
      final envelope = ProtoWriter()..writeMessage(2, data.toBytes());

      final res = TiebaProtoCodec.decodeFrsPageResponse(envelope.toBytes());
      expect(res.currentUser?.id, 777);
      expect(res.currentUser?.isBawu, isTrue);
      expect(res.forum.managerIds, [1001, 1002]);
    });
  });

  group('M4 自定义表情包与图片水印设置', () {
    test('StickerStore 创建分组、导入、重命名与删除闭环', () async {
      final tempDir = await Directory.systemTemp.createTemp('frosted_stk_test_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      final srcFile = File('${tempDir.path}/src.png');
      await srcFile.writeAsBytes([137, 80, 78, 71, 13, 10, 26, 10]);

      final db = LocalDb.inMemory();
      final store = StickerStore(
        db,
        storageDirOverride: Directory('${tempDir.path}/store'),
      );
      store.createGroup('空分组');
      expect(store.groups, contains('空分组'));

      final added = await store.importFiles(
        groupName: '梗图',
        files: [srcFile],
      );
      expect(added, 1);
      expect(store.stickersIn('梗图'), hasLength(1));

      await store.renameGroup('梗图', '收藏梗图');
      expect(store.stickersIn('收藏梗图'), hasLength(1));

      final item = store.stickersIn('收藏梗图').first;
      expect(File(item.filePath).existsSync(), isTrue);

      await store.deleteGroup('收藏梗图');
      expect(store.stickersIn('收藏梗图'), isEmpty);
      expect(File(item.filePath).existsSync(), isFalse);
    });

    test('FrostedSettings picWatermarkType 默认 0 且持久化 0..2', () async {
      SharedPreferences.setMockInitialValues({});
      final settings = FrostedSettings(await SharedPreferences.getInstance());
      expect(settings.picWatermarkType, 0);

      await settings.setPicWatermarkType(2);
      expect(settings.picWatermarkType, 2);

      await settings.setPicWatermarkType(9);
      expect(settings.picWatermarkType, 2);

      final reloaded = FrostedSettings(await SharedPreferences.getInstance());
      expect(reloaded.picWatermarkType, 2);
    });
  });
}
