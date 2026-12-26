import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/html_text.dart';
import 'local_db.dart';
import 'models.dart';

/// 离线看帖缓存服务：SQLite 存储帖子/楼层 JSON，图片落在独立 `offline_media/<tid>/` 目录。
abstract final class OfflineThreadService {
  static Future<Directory> _rootDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory(p.join(base.path, 'offline_media'));
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  static Future<Directory> threadMediaDir(int threadId) async {
    final root = await _rootDir();
    final dir = Directory(p.join(root.path, '$threadId'));
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  static String _extForUrl(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    for (final ext in ['.png', '.webp', '.gif', '.jpeg', '.jpg']) {
      if (path.endsWith(ext)) return ext;
    }
    return '.jpg';
  }

  static Future<String?> _downloadImage({
    required Dio dio,
    required Directory dir,
    required String url,
  }) async {
    final clean = url.trim();
    if (clean.isEmpty) return null;
    final key = sha1.convert(utf8.encode(clean)).toString();
    final file = File(p.join(dir.path, '$key${_extForUrl(clean)}'));
    if (file.existsSync() && file.lengthSync() > 0) return file.path;
    try {
      final resp = await dio.get<List<int>>(
        clean,
        options: Options(responseType: ResponseType.bytes),
      );
      final bytes = resp.data;
      if (bytes != null && bytes.isNotEmpty) {
        await file.writeAsBytes(bytes, flush: true);
        return file.path;
      }
    } on Object {
      // 单张失败不阻断整帖离线缓存
    }
    return null;
  }

  static Future<({int postCount, int mediaBytes})> saveThread({
    required LocalDb db,
    required Dio dio,
    required TiebaThread thread,
    required TiebaPost? firstFloor,
    required List<TiebaPost> posts,
    bool downloadImages = true,
  }) async {
    final tid = thread.effectiveId;
    var mediaBytes = 0;
    Directory? mediaDir;
    if (downloadImages && tid > 0) {
      mediaDir = await threadMediaDir(tid);
      final urls = <String>{};
      for (final post in [?firstFloor, ...posts]) {
        for (final node in post.content) {
          if (node is RichImageNode && node.url.isNotEmpty) {
            urls.add(node.url);
          }
        }
      }
      for (final url in urls.take(80)) {
        await _downloadImage(dio: dio, dir: mediaDir, url: url);
      }
      if (mediaDir.existsSync()) {
        for (final entity in mediaDir.listSync()) {
          if (entity is File) mediaBytes += entity.lengthSync();
        }
      }
    }

    final postRecords = <OfflinePostRecord>[];
    final seenIds = <int>{};
    if (firstFloor != null) {
      seenIds.add(firstFloor.id);
      postRecords.add(
        OfflinePostRecord(
          threadId: tid,
          postId: firstFloor.id,
          floor: firstFloor.floor > 0 ? firstFloor.floor : 1,
          isFirst: true,
          postJson: jsonEncode(_encodePost(firstFloor)),
        ),
      );
    }
    for (final p in posts) {
      if (!seenIds.add(p.id)) continue;
      postRecords.add(
        OfflinePostRecord(
          threadId: tid,
          postId: p.id,
          floor: p.floor,
          isFirst: p.floor == 1,
          postJson: jsonEncode(_encodePost(p)),
        ),
      );
    }

    await db.saveOfflineThread(
      thread: OfflineThreadRecord(
        threadId: tid,
        forumId: thread.forumId,
        forumName: thread.forumName,
        title: thread.displayTitle,
        authorName: (firstFloor?.author ?? thread.author).displayName,
        postCount: postRecords.length,
        mediaBytes: mediaBytes,
        savedAt: DateTime.now().millisecondsSinceEpoch,
        threadJson: jsonEncode(_encodeThread(thread)),
      ),
      posts: postRecords,
    );
    return (postCount: postRecords.length, mediaBytes: mediaBytes);
  }

  static Future<ThreadPageResult?> loadOfflineThread(
    LocalDb db,
    int threadId,
  ) async {
    final rec = await db.getOfflineThread(threadId);
    if (rec == null) return null;
    final postRecs = await db.getOfflinePosts(threadId);
    final thread = _decodeThread(
      jsonDecode(rec.threadJson) as Map<String, dynamic>,
    );
    TiebaPost? firstFloor;
    final replies = <TiebaPost>[];
    for (final pr in postRecs) {
      final post = _decodePost(
        jsonDecode(pr.postJson) as Map<String, dynamic>,
      );
      if (pr.isFirst || post.floor == 1) {
        firstFloor ??= post;
      } else {
        replies.add(post);
      }
    }
    return ThreadPageResult(
      thread: thread,
      forum: TiebaForum(id: thread.forumId, name: thread.forumName),
      page: TiebaPageInfo(
        currentPage: 1,
        totalPage: 1,
        totalCount: replies.length + (firstFloor != null ? 1 : 0),
        hasMore: false,
      ),
      firstFloorPost: firstFloor,
      posts: replies,
    );
  }

  static Future<void> deleteOfflineThread(LocalDb db, int threadId) async {
    await db.deleteOfflineThread(threadId);
    try {
      final root = await _rootDir();
      final dir = Directory(p.join(root.path, '$threadId'));
      if (dir.existsSync()) await dir.delete(recursive: true);
    } on Object {
      // 测试或无目录环境忽略
    }
  }

  static Future<void> clearAllOfflineThreads(LocalDb db) async {
    await db.clearOfflineThreads();
    try {
      final root = await _rootDir();
      if (root.existsSync()) await root.delete(recursive: true);
    } on Object {
      // 忽略
    }
  }

  static Future<int> totalMediaBytes() async {
    try {
      final root = await _rootDir();
      if (!root.existsSync()) return 0;
      var total = 0;
      for (final entity in root.listSync(recursive: true)) {
        if (entity is File) total += entity.lengthSync();
      }
      return total;
    } on Object {
      return 0;
    }
  }

  // ---- Serialization Helpers ----

  static Map<String, Object?> _encodeUser(TiebaUser u) => {
    'id': u.id,
    'name': u.name,
    'nameShow': u.nameShow,
    'portrait': u.portrait,
    'levelId': u.levelId,
    'levelName': u.levelName,
    'isBawu': u.isBawu,
    'bawuType': u.bawuType,
    'ipAddress': u.ipAddress,
  };

  static TiebaUser _decodeUser(Map<String, dynamic>? m) {
    if (m == null) return const TiebaUser();
    return TiebaUser(
      id: (m['id'] as num?)?.toInt() ?? 0,
      name: (m['name'] ?? '').toString(),
      nameShow: (m['nameShow'] ?? '').toString(),
      portrait: (m['portrait'] ?? '').toString(),
      levelId: (m['levelId'] as num?)?.toInt() ?? 0,
      levelName: (m['levelName'] ?? '').toString(),
      isBawu: m['isBawu'] == true,
      bawuType: (m['bawuType'] ?? '').toString(),
      ipAddress: (m['ipAddress'] ?? '').toString(),
    );
  }

  static Map<String, Object?> _encodeAgree(TiebaAgree a) => {
    'agreeNum': a.agreeNum,
    'disagreeNum': a.disagreeNum,
    'diffAgreeNum': a.diffAgreeNum,
    'hasAgree': a.hasAgree,
    'agreeType': a.agreeType,
  };

  static TiebaAgree _decodeAgree(Map<String, dynamic>? m) {
    if (m == null) return const TiebaAgree();
    return TiebaAgree(
      agreeNum: (m['agreeNum'] as num?)?.toInt() ?? 0,
      disagreeNum: (m['disagreeNum'] as num?)?.toInt() ?? 0,
      diffAgreeNum: (m['diffAgreeNum'] as num?)?.toInt() ?? 0,
      hasAgree: (m['hasAgree'] as num?)?.toInt() ?? 0,
      agreeType: (m['agreeType'] as num?)?.toInt() ?? 0,
    );
  }

  static Map<String, Object?> _encodeNode(TiebaRichNode n) => switch (n) {
    RichTextNode(:final text) => {'t': 'text', 'text': text},
    RichLinkNode(:final label, :final url) => {
      't': 'link',
      'label': label,
      'url': url,
    },
    RichEmoticonNode(:final id, :final name) => {
      't': 'emo',
      'id': id,
      'name': name,
    },
    RichAtNode(:final text, :final uid) => {'t': 'at', 'text': text, 'uid': uid},
    RichImageNode(
      :final url,
      :final originUrl,
      :final width,
      :final height,
    ) => {
      't': 'img',
      'url': url,
      'originUrl': originUrl,
      'width': width,
      'height': height,
    },
    RichVideoNode(
      :final coverUrl,
      :final videoUrl,
      :final webUrl,
      :final width,
      :final height,
      :final duration,
    ) => {
      't': 'video',
      'coverUrl': coverUrl,
      'videoUrl': videoUrl,
      'webUrl': webUrl,
      'width': width,
      'height': height,
      'duration': duration,
    },
    RichVoiceNode(:final md5, :final durationMs) => {
      't': 'voice',
      'md5': md5,
      'durationMs': durationMs,
    },
  };

  static TiebaRichNode? _decodeNode(Map<String, dynamic> m) {
    return switch (m['t']) {
      'text' => RichTextNode((m['text'] ?? '').toString()),
      'link' => RichLinkNode(
        label: (m['label'] ?? '').toString(),
        url: (m['url'] ?? '').toString(),
      ),
      'emo' => RichEmoticonNode(
        id: (m['id'] ?? '').toString(),
        name: (m['name'] ?? '').toString(),
      ),
      'at' => RichAtNode(
        text: (m['text'] ?? '').toString(),
        uid: (m['uid'] as num?)?.toInt() ?? 0,
      ),
      'img' => RichImageNode(
        url: (m['url'] ?? '').toString(),
        originUrl: (m['originUrl'] ?? '').toString(),
        width: (m['width'] as num?)?.toInt() ?? 0,
        height: (m['height'] as num?)?.toInt() ?? 0,
      ),
      'video' => RichVideoNode(
        coverUrl: (m['coverUrl'] ?? '').toString(),
        videoUrl: (m['videoUrl'] ?? '').toString(),
        webUrl: (m['webUrl'] ?? '').toString(),
        width: (m['width'] as num?)?.toInt() ?? 0,
        height: (m['height'] as num?)?.toInt() ?? 0,
        duration: (m['duration'] as num?)?.toInt() ?? 0,
      ),
      'voice' => RichVoiceNode(
        md5: (m['md5'] ?? '').toString(),
        durationMs: (m['durationMs'] as num?)?.toInt() ?? 0,
      ),
      _ => null,
    };
  }

  static Map<String, Object?> _encodeThread(TiebaThread t) => {
    'id': t.id,
    'threadId': t.threadId,
    'title': t.title,
    'abstractText': t.abstractText,
    'forumId': t.forumId,
    'forumName': t.forumName,
    'forumAvatar': t.forumAvatar,
    'replyNum': t.replyNum,
    'viewNum': t.viewNum,
    'createTime': t.createTime,
    'author': _encodeUser(t.author),
    'agree': _encodeAgree(t.agree),
    'isShareThread': t.isShareThread,
    if (t.originThread != null)
      'originThread': {
        'title': t.originThread!.title,
        'abstractText': t.originThread!.abstractText,
        'forumId': t.originThread!.forumId,
        'forumName': t.originThread!.forumName,
        'threadId': t.originThread!.threadId,
        'replyNum': t.originThread!.replyNum,
        'isDeleted': t.originThread!.isDeleted,
        'author': _encodeUser(t.originThread!.author),
      },
  };

  static TiebaThread _decodeThread(Map<String, dynamic> m) {
    final isShareThread = m['isShareThread'] == true;
    final originRaw = m['originThread'];
    final origin = isShareThread && originRaw is Map<String, dynamic>
        ? TiebaOriginThread(
            title: (originRaw['title'] ?? '').toString(),
            abstractText: (originRaw['abstractText'] ?? '').toString(),
            forumId: (originRaw['forumId'] as num?)?.toInt() ?? 0,
            forumName: (originRaw['forumName'] ?? '').toString(),
            threadId: (originRaw['threadId'] ?? '').toString(),
            replyNum: (originRaw['replyNum'] as num?)?.toInt() ?? 0,
            isDeleted: originRaw['isDeleted'] == true,
            author: _decodeUser(
              originRaw['author'] as Map<String, dynamic>?,
            ),
          )
        : null;
    return TiebaThread(
      id: (m['id'] as num?)?.toInt() ?? 0,
      threadId: (m['threadId'] as num?)?.toInt() ?? 0,
      title: (m['title'] ?? '').toString(),
      abstractText: (m['abstractText'] ?? '').toString(),
      forumId: (m['forumId'] as num?)?.toInt() ?? 0,
      forumName: (m['forumName'] ?? '').toString(),
      forumAvatar: (m['forumAvatar'] ?? '').toString(),
      replyNum: (m['replyNum'] as num?)?.toInt() ?? 0,
      viewNum: (m['viewNum'] as num?)?.toInt() ?? 0,
      createTime: (m['createTime'] as num?)?.toInt() ?? 0,
      author: _decodeUser(m['author'] as Map<String, dynamic>?),
      agree: _decodeAgree(m['agree'] as Map<String, dynamic>?),
      isShareThread: isShareThread && origin != null && origin.hasAnyInfo,
      originThread: origin != null && origin.hasAnyInfo ? origin : null,
    );
  }

  static Map<String, Object?> _encodePost(TiebaPost p) => {
    'id': p.id,
    'title': p.title,
    'floor': p.floor,
    'time': p.time,
    'authorId': p.authorId,
    'author': _encodeUser(p.author),
    'agree': _encodeAgree(p.agree),
    'isTopAgreePost': p.isTopAgreePost,
    'subPostNumber': p.subPostNumber,
    'content': [for (final n in p.content) _encodeNode(n)],
    'subPosts': [
      for (final sp in p.subPosts)
        {
          'id': sp.id,
          'time': sp.time,
          'authorId': sp.authorId,
          'author': _encodeUser(sp.author),
          'agree': _encodeAgree(sp.agree),
          'content': [for (final n in sp.content) _encodeNode(n)],
        },
    ],
  };

  static TiebaPost _decodePost(Map<String, dynamic> m) {
    final contentRaw = m['content'];
    final content = <TiebaRichNode>[
      if (contentRaw is List)
        for (final item in contentRaw)
          if (item is Map<String, dynamic>) ?_decodeNode(item),
    ];
    final subsRaw = m['subPosts'];
    final subs = <TiebaSubPost>[
      if (subsRaw is List)
        for (final item in subsRaw)
          if (item is Map<String, dynamic>)
            TiebaSubPost(
              id: (item['id'] as num?)?.toInt() ?? 0,
              time: (item['time'] as num?)?.toInt() ?? 0,
              authorId: (item['authorId'] as num?)?.toInt() ?? 0,
              author: _decodeUser(item['author'] as Map<String, dynamic>?),
              agree: _decodeAgree(item['agree'] as Map<String, dynamic>?),
              content: [
                if (item['content'] is List)
                  for (final sn in item['content'] as List)
                    if (sn is Map<String, dynamic>) ?_decodeNode(sn),
              ],
            ),
    ];
    return TiebaPost(
      id: (m['id'] as num?)?.toInt() ?? 0,
      title: (m['title'] ?? '').toString(),
      floor: (m['floor'] as num?)?.toInt() ?? 0,
      time: (m['time'] as num?)?.toInt() ?? 0,
      authorId: (m['authorId'] as num?)?.toInt() ?? 0,
      author: _decodeUser(m['author'] as Map<String, dynamic>?),
      agree: _decodeAgree(m['agree'] as Map<String, dynamic>?),
      isTopAgreePost: m['isTopAgreePost'] == true,
      subPostNumber: (m['subPostNumber'] as num?)?.toInt() ?? 0,
      content: content,
      subPosts: subs,
    );
  }
}
