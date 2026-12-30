import 'package:prism_ui/icons/icons.dart';

/// TiebaFrosted 24 栅格单线居中矢量图标映射。
///
/// 全部符号统一指向 `prism_ui` 单线真源（[ActionGlyphs] / [SettingsGlyphs] / [Glyphs]），
/// 消除旧版实心外轮廓 SVG 经描边产生的双重线型与发虚问题，并保持既有公开名称完全兼容。
abstract final class FrostedGlyphs {
  static const home = ActionGlyphs.home;
  static const explore = ActionGlyphs.explore;
  static const bell = ActionGlyphs.bell;
  static const person = ActionGlyphs.person;
  static const forum = ActionGlyphs.forum;
  static const search = Glyphs.search;
  static const thumbUp = ActionGlyphs.thumbUp;
  static const like = ActionGlyphs.heart;
  static const comment = ActionGlyphs.comment;
  static const bookmark = ActionGlyphs.bookmark;
  static const share = ActionGlyphs.share;
  static const signIn = ActionGlyphs.signIn;
  static const calendarCheck = SettingsGlyphs.checkIn;
  static const wrench = ActionGlyphs.wrench;
  static const clock = ActionGlyphs.clock;
  static const shield = SettingsGlyphs.shield;
  static const flame = ActionGlyphs.flame;
  static const refresh = ActionGlyphs.refresh;
  static const more = ActionGlyphs.moreHorizontal;
  static const add = Glyphs.add;
  static const send = ActionGlyphs.send;
  static const download = ActionGlyphs.download;
  static const openExternal = ActionGlyphs.openExternal;
  static const play = ActionGlyphs.play;
  static const image = ActionGlyphs.image;
  static const emoji = ActionGlyphs.emoji;
  static const delete = ActionGlyphs.delete;
  static const link = ActionGlyphs.link;
  static const pin = Glyphs.pin;
  static const star = ActionGlyphs.star;
  static const palette = Glyphs.palette;
  static const sort = Glyphs.sort;
  static const key = ActionGlyphs.key;
  static const info = ActionGlyphs.info;
  static const follow = ActionGlyphs.people;
  static const at = ActionGlyphs.at;
  static const rule = ActionGlyphs.rule;
  static const edit = Glyphs.edit;
  static const copy = Glyphs.copy;
  static const layoutList = ActionGlyphs.list;
  static const layoutGrid = ActionGlyphs.grid;
  static const tablet = SettingsGlyphs.tablet;
  static const dock = SettingsGlyphs.dock;
  static const pause = ActionGlyphs.pause;
  static const volumeOn = ActionGlyphs.volumeOn;
  static const volumeOff = ActionGlyphs.volumeOff;
  static const fullscreen = ActionGlyphs.fullscreen;
  static const fullscreenExit = ActionGlyphs.fullscreenExit;
  static const voice = ActionGlyphs.voice;
  static const draft = ActionGlyphs.draft;
  static const dislike = ActionGlyphs.thumbDown;
  static const bellOff = ActionGlyphs.bellOff;
  static const filter = ActionGlyphs.filter;
  static const bookmarkOutline = ActionGlyphs.bookmarkOutline;
  static const block = ActionGlyphs.block;
  static const longImage = ActionGlyphs.longImage;
  static const arrowUp = ActionGlyphs.arrowUp;
  static const logout = ActionGlyphs.logout;
  static const textSize = SettingsGlyphs.typography;

  /// 单线键盘图标：圆角外框 + 两排按键 + 空格条，供表情面板展开时切换回键盘。
  static const keyboard = Glyph([
    GlyphBox(3.2, 6.2, 20.8, 17.8, 2.8),
    GlyphCircle(7.0, 9.7, 0.62, role: GlyphRole.detail, solid: true),
    GlyphCircle(10.0, 9.7, 0.62, role: GlyphRole.detail, solid: true),
    GlyphCircle(13.0, 9.7, 0.62, role: GlyphRole.detail, solid: true),
    GlyphCircle(16.0, 9.7, 0.62, role: GlyphRole.detail, solid: true),
    GlyphCircle(7.0, 12.3, 0.62, role: GlyphRole.detail, solid: true),
    GlyphCircle(10.0, 12.3, 0.62, role: GlyphRole.detail, solid: true),
    GlyphCircle(13.0, 12.3, 0.62, role: GlyphRole.detail, solid: true),
    GlyphCircle(16.0, 12.3, 0.62, role: GlyphRole.detail, solid: true),
    GlyphPolyline([
      GlyphVertex(8.2, 15.0),
      GlyphVertex(15.8, 15.0),
    ], role: GlyphRole.detail),
  ]);

  /// 复制链接：一段链环旁叠一张复制纸，用来和「复制正文」区分。
  static const copyLink = Glyph([
    GlyphPath(
      'M9.6 14.6L7.7 16.5C6.5 17.7 4.6 17.7 3.4 16.5'
      'C2.2 15.3 2.2 13.4 3.4 12.2L7.5 8.1'
      'C8.7 6.9 10.6 6.9 11.8 8.1',
      role: GlyphRole.line,
    ),
    GlyphPath(
      'M14.4 9.4L16.3 7.5C17.5 6.3 19.4 6.3 20.6 7.5'
      'C21.8 8.7 21.8 10.6 20.6 11.8L16.5 15.9'
      'C15.3 17.1 13.4 17.1 12.2 15.9',
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(9.8, 10.0),
      GlyphVertex(9.8, 18.8, 2.0),
      GlyphVertex(18.6, 18.8, 2.0),
      GlyphVertex(18.6, 13.4),
    ], role: GlyphRole.detail),
  ]);

  /// 发私信给好友：私信气泡里带一个向右的发送箭头，区别于公开转发图标。
  static const sendDm = Glyph([
    GlyphPath(
      'M4.0 7.2C4.0 5.4 5.4 4.0 7.2 4.0H16.8C18.6 4.0 20.0 5.4 20.0 7.2V13.6'
      'C20.0 15.4 18.6 16.8 16.8 16.8H9.8L5.4 20.0'
      'C4.7 20.5 4.0 20.0 4.0 19.2Z',
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(9.0, 10.4),
      GlyphVertex(15.0, 10.4),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(13.2, 8.4),
      GlyphVertex(15.4, 10.4, 0.4),
      GlyphVertex(13.2, 12.4),
    ], role: GlyphRole.detail),
  ]);

  /// 按层查看转发链：两张错层的小卡片叠出层级，区别于一次转发的双箭头。
  static const repostChain = Glyph([
    GlyphBox(3.2, 4.0, 14.8, 15.6, 2.2, role: GlyphRole.detail),
    GlyphBox(9.0, 8.4, 20.6, 20.0, 2.2),
    GlyphPolyline([
      GlyphVertex(6.2, 9.8),
      GlyphVertex(11.6, 9.8),
    ], role: GlyphRole.detail),
  ]);

  /// 导出离线归档：带盖归档盒 + 向下箭头。
  static const archive = Glyph([
    GlyphPolyline([
      GlyphVertex(4.0, 7.0),
      GlyphVertex(20.0, 7.0),
    ], role: GlyphRole.line),
    GlyphPath(
      'M5.2 7.0V18.2C5.2 19.4 6.1 20.2 7.3 20.2H16.7'
      'C17.9 20.2 18.8 19.4 18.8 18.2V7.0',
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(9.6, 7.0),
      GlyphVertex(9.6, 5.0, 1.4),
      GlyphVertex(14.4, 5.0, 1.4),
      GlyphVertex(14.4, 7.0),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12.0, 10.0),
      GlyphVertex(12.0, 16.0),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(9.2, 13.4),
      GlyphVertex(12.0, 16.2, 0.4),
      GlyphVertex(14.8, 13.4),
    ], role: GlyphRole.detail),
  ]);
}
