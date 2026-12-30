import '../data/models.dart';
import 'html_text.dart';

/// 将帖子及楼层导出为结构清晰的 Markdown 文本。
String renderThreadMarkdown({
  required TiebaThread thread,
  TiebaPost? firstFloor,
  required List<TiebaPost> posts,
  bool onlyLz = false,
  bool includeSubPosts = true,
  bool includeImages = true,
  DateTime? exportedAt,
}) {
  final buf = StringBuffer();
  final title = thread.displayTitle.isNotEmpty
      ? thread.displayTitle
      : '帖子 #${thread.effectiveId}';
  final lzId = firstFloor?.author.id ?? thread.author.id;
  final url = 'https://tieba.baidu.com/p/${thread.effectiveId}';
  final forum = thread.forumName.trim();
  final author = (firstFloor?.author ?? thread.author).displayName;

  buf.writeln('# $title');
  buf.writeln();
  if (forum.isNotEmpty) buf.writeln('- **贴吧**：$forum吧');
  buf.writeln('- **作者**：$author');
  buf.writeln('- **链接**：$url');
  if (thread.displayReplyNum > 0) {
    buf.writeln('- **回复**：${thread.displayReplyNum}');
  }
  if (exportedAt != null) {
    buf.writeln('- **导出时间**：${exportedAt.toIso8601String()}');
  }
  if (onlyLz) buf.writeln('- **范围**：仅楼主');
  buf.writeln();

  if (firstFloor != null) {
    buf.writeln('## 1楼（主楼） · ${firstFloor.author.displayName}');
    if (firstFloor.time > 0) {
      buf.writeln('> ${_formatIsoDate(firstFloor.time)}');
    }
    buf.writeln();
    buf.writeln(
      _renderNodes(firstFloor.content, includeImages: includeImages),
    );
    buf.writeln();
  }

  for (final post in posts) {
    if (post.floor <= 1) continue;
    final isLz = lzId > 0 && post.author.id == lzId;
    if (onlyLz && !isLz) continue;

    final badges = [
      if (isLz) '楼主',
      if (post.author.isBawu) '吧务',
      if (post.isTopAgreePost) '神评',
    ].join(' / ');
    final suffix = badges.isEmpty ? '' : '（$badges）';

    buf.writeln('---');
    buf.writeln();
    buf.writeln(
      '### ${post.floor}楼 · ${post.author.displayName}$suffix',
    );
    if (post.time > 0) {
      buf.writeln('> ${_formatIsoDate(post.time)}');
    }
    buf.writeln();
    buf.writeln(_renderNodes(post.content, includeImages: includeImages));
    buf.writeln();

    if (includeSubPosts && post.subPosts.isNotEmpty) {
      for (final sp in post.subPosts) {
        final spIsLz = lzId > 0 && sp.author.id == lzId;
        if (onlyLz && !spIsLz) continue;
        final text = _renderNodes(
          sp.content,
          includeImages: includeImages,
        ).replaceAll('\n', ' ');
        buf.writeln(
          '- **${sp.author.displayName}${spIsLz ? " [楼主]" : ""}**：$text',
        );
      }
      buf.writeln();
    }
  }

  return '${buf.toString().trimRight()}\n';
}

String _renderNodes(
  List<TiebaRichNode> nodes, {
  required bool includeImages,
}) {
  final out = StringBuffer();
  for (final n in nodes) {
    switch (n) {
      case RichTextNode(:final text):
        out.write(text);
      case RichAtNode(:final text):
        out.write(text);
      case RichEmoticonNode(:final name):
        out.write('#($name)');
      case RichLinkNode(:final label, :final url):
        final cleanUrl = url.trim();
        final cleanLabel = label.trim().isEmpty ? cleanUrl : label.trim();
        if (cleanUrl.isNotEmpty) {
          out.write('[$cleanLabel]($cleanUrl)');
        } else {
          out.write(cleanLabel);
        }
      case RichImageNode(:final url, :final originUrl):
        final target = originUrl.isNotEmpty ? originUrl : url;
        if (includeImages && target.isNotEmpty) {
          out.write('\n\n![]($target)\n\n');
        } else {
          out.write('[图片]');
        }
      case RichVideoNode(:final videoUrl, :final webUrl):
        final link = videoUrl.isNotEmpty ? videoUrl : webUrl;
        out.write(link.isNotEmpty ? '\n\n[视频]($link)\n\n' : '[视频]');
      case RichVoiceNode(:final durationMs):
        final sec = (durationMs / 1000).round();
        out.write('[语音 ${sec}s]');
    }
  }
  return out.toString().trim();
}

String _formatIsoDate(int timestampSec) {
  final ms = timestampSec > 100000000000 ? timestampSec : timestampSec * 1000;
  final dt = DateTime.fromMillisecondsSinceEpoch(ms);
  String two(int v) => v < 10 ? '0$v' : '$v';
  return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
}
