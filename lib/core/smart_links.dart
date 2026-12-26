import 'links.dart';

/// 文本中识别出的可点击智能片段。
enum SmartLinkKind { plainText, url, bilibili }

class SmartTextSpan {
  const SmartTextSpan({
    required this.kind,
    required this.text,
    this.url = '',
  });

  final SmartLinkKind kind;
  final String text;
  final String url;
}

final RegExp _smartTokenRegex = RegExp(
  r'(https?://[A-Za-z0-9\-._~:/?#\[\]@!$&'
  "'"
  r'()*+,;=%]+)'
  r'|(?<![A-Za-z0-9_])(BV1[0-9A-Za-z]{9})(?![A-Za-z0-9_])'
  r'|(?<![A-Za-z0-9_])([aA][vV]\d{4,12})(?![A-Za-z0-9_])',
);

final RegExp _clipboardTiebaRegex = RegExp(
  r'((?:https?://(?:(?:[a-z0-9\-]+\.)?tieba|tiebac|wapp)\.baidu\.com/[^\s<>"{}|\\^`\u4e00-\u9fff\u3000-\u303f\uff00-\uffef]*)'
  r'|(?:tieba://[^\s<>"{}|\\^`]+)'
  r'|(?:com\.baidu\.tieba://unidispatch/[^\s<>"{}|\\^`]+))',
  caseSensitive: false,
);

const _trailingTrimChars = '.,;:!?)]}\'"';

String _stripTrailingPunctuation(String raw) {
  var end = raw.length;
  while (end > 0) {
    final ch = raw[end - 1];
    if (_trailingTrimChars.contains(ch)) {
      if (ch == ')' &&
          '('.allMatches(raw.substring(0, end)).length ==
              ')'.allMatches(raw.substring(0, end)).length) {
        break;
      }
      end--;
      continue;
    }
    break;
  }
  return raw.substring(0, end);
}

/// 将纯文本拆分为普通文本、外链 URL 与 B站 `BV`/`av` 号片段。
///
/// 保持原始字符串无损拼接；未命中任何链接时返回单个 [SmartLinkKind.plainText]。
List<SmartTextSpan> splitSmartText(String text) {
  if (text.isEmpty) return const [];
  final out = <SmartTextSpan>[];
  var cursor = 0;

  for (final m in _smartTokenRegex.allMatches(text)) {
    if (m.start > cursor) {
      out.add(
        SmartTextSpan(
          kind: SmartLinkKind.plainText,
          text: text.substring(cursor, m.start),
        ),
      );
    }

    final rawUrl = m.group(1);
    final bv = m.group(2);
    final av = m.group(3);
    if (rawUrl != null) {
      final clean = _stripTrailingPunctuation(rawUrl);
      if (clean.length > 'https://'.length) {
        out.add(
          SmartTextSpan(kind: SmartLinkKind.url, text: clean, url: clean),
        );
        if (clean.length < rawUrl.length) {
          out.add(
            SmartTextSpan(
              kind: SmartLinkKind.plainText,
              text: rawUrl.substring(clean.length),
            ),
          );
        }
      } else {
        out.add(SmartTextSpan(kind: SmartLinkKind.plainText, text: rawUrl));
      }
    } else if (bv != null) {
      out.add(
        SmartTextSpan(
          kind: SmartLinkKind.bilibili,
          text: bv,
          url: 'https://www.bilibili.com/video/$bv',
        ),
      );
    } else if (av != null) {
      final numId = av.substring(2);
      out.add(
        SmartTextSpan(
          kind: SmartLinkKind.bilibili,
          text: av,
          url: 'https://www.bilibili.com/video/av$numId',
        ),
      );
    }
    cursor = m.end;
  }

  if (cursor < text.length) {
    out.add(
      SmartTextSpan(
        kind: SmartLinkKind.plainText,
        text: text.substring(cursor),
      ),
    );
  }
  return out;
}

/// 从剪贴板文本中提取可直跳的贴吧链接（帖子 / 贴吧 / 用户）。
///
/// 会忽略普通网页链接或无关文字，避免误弹窗。
({String rawUrl, TiebaLink link, String label})? extractTiebaClipboardLink(
  String? raw,
) {
  if (raw == null) return null;
  final text = raw.trim();
  if (text.isEmpty || text.length > 2000) return null;

  for (final m in _clipboardTiebaRegex.allMatches(text)) {
    final candidate = _stripTrailingPunctuation(m.group(1) ?? '');
    if (candidate.isEmpty) continue;
    final link = parseTiebaLink(candidate);
    switch (link) {
      case TiebaThreadLink(:final threadId):
        return (rawUrl: candidate, link: link, label: '打开帖子 #$threadId');
      case TiebaForumLink(:final forumName):
        return (rawUrl: candidate, link: link, label: '进入「$forumName吧」');
      case TiebaUserLink(:final uid, :final portrait):
        final hint = uid != null && uid > 0
            ? 'UID $uid'
            : (portrait ?? '');
        return (rawUrl: candidate, link: link, label: '打开用户主页 $hint'.trim());
      case TiebaWebLink():
        continue;
    }
  }
  return null;
}
