import 'package:flutter/widgets.dart';

import 'nav.dart';
import 'pages/sticker_manage_page.dart';
import 'routes.dart';

/// 设置页搜索索引条目：支持中文标题、分组、说明、常用别名与拼音首字母匹配。
class SettingsSearchEntry {
  const SettingsSearchEntry({
    required this.title,
    required this.section,
    required this.subtitle,
    required this.keywords,
    required this.onOpen,
  });

  final String title;
  final String section;
  final String subtitle;
  final List<String> keywords;
  final void Function(BuildContext context) onOpen;

  bool matches(String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return false;
    final parts = q.split(RegExp(r'\s+')).where((e) => e.isNotEmpty);
    final haystack = [
      title,
      section,
      subtitle,
      ...keywords,
    ].join(' ').toLowerCase();
    return parts.every(haystack.contains);
  }
}

const List<SettingsSearchEntry> settingsSearchIndex = [
  SettingsSearchEntry(
    title: '外观与 MD Glass',
    section: '界面与外观',
    subtitle: 'Prism 液态玻璃 / Material 3 Expressive、深浅色、纯黑、圆角、对比度、减少动效',
    keywords: ['wg', 'zt', 'ys', 'ah', 'ms', 'bl', 'yj', 'dh', 'tb', '主题', '暗黑', '深色', '浅色', '纯黑', '玻璃', '圆角', '强调色', '莫奈', 'monet', 'm3', 'prism', '图标', '桌面图标', '动画'],
    onOpen: openSettingsTheme,
  ),
  SettingsSearchEntry(
    title: '自定义调色盘',
    section: '界面与外观',
    subtitle: '收藏和管理自定义主题强调色',
    keywords: ['tsp', 'ys', 'zt', '颜色', '色相', '配色', '强调色'],
    onOpen: openSettingsPalette,
  ),
  SettingsSearchEntry(
    title: '自定义背景',
    section: '界面与外观',
    subtitle: '全局背景图、模糊度与 Monet 取色',
    keywords: ['bj', 'tp', 'mh', '壁纸', '背景图', '模糊', '取色'],
    onOpen: openBackgroundSettings,
  ),
  SettingsSearchEntry(
    title: '底栏样式',
    section: '界面与外观',
    subtitle: '悬浮式药丸 / 固定式通栏、清透液态玻璃折射',
    keywords: ['dl', 'ys', 'xf', 'gd', '导航栏', '底部', '折射', '磨砂'],
    onOpen: openSettingsDockStyle,
  ),
  SettingsSearchEntry(
    title: '自定义显示',
    section: '界面与外观',
    subtitle: '隐藏动态入口、隐藏回帖、卡片排法、信息流预览图大小、无图模式',
    keywords: ['zdy', 'xs', 'wt', 'tp', 'dt', '卡片', '预览图', '大图', '紧凑', '无图', '隐藏动态', '隐藏回复', '用户名', '昵称'],
    onOpen: openSettingsCustom,
  ),
  SettingsSearchEntry(
    title: '信息流预览图大小',
    section: '自定义显示',
    subtitle: '紧凑 / 标准 / 大图 三档预览尺寸',
    keywords: ['ylt', 'dx', 'tp', 'sl', '图片大小', '缩略图', '大图', '紧凑', '信息流'],
    onOpen: openSettingsCustom,
  ),
  SettingsSearchEntry(
    title: '评论区样式',
    section: '界面与外观',
    subtitle: '卡片 / 融合版式、楼层间距与留白',
    keywords: ['plq', 'ys', 'kp', 'rh', 'jj', 'lw', '楼层', '融合', '卡片', '间距', '留白'],
    onOpen: openSettingsComment,
  ),
  SettingsSearchEntry(
    title: '字体与字号',
    section: '界面与外观',
    subtitle: '全局缩放、阅读行距、分类微调（标题/正文/回复/楼中楼）、自定义字体',
    keywords: ['zt', 'zh', 'hj', 'yd', 'zdy', '字体', '字号', '行距', '行高', '字重', 'ttf', 'otf', '粗细', '缩放'],
    onOpen: openSettingsFont,
  ),
  SettingsSearchEntry(
    title: '阅读行距',
    section: '字体与字号',
    subtitle: '全局阅读行距滑杆与分类行距微调',
    keywords: ['ydhj', 'hj', 'hg', 'pb', '行距', '行高', '排版', '段落'],
    onOpen: openSettingsFont,
  ),
  SettingsSearchEntry(
    title: '底栏项目排序',
    section: '界面与外观',
    subtitle: '调整底栏「首页 / 动态 / 消息 / 我的」顺序',
    keywords: ['dl', 'px', 'sx', '底栏', '排序', '顺序', 'tab'],
    onOpen: openSettingsDock,
  ),
  SettingsSearchEntry(
    title: '账号管理',
    section: '账号与内容',
    subtitle: '网页登录、Cookie 登录、多账号切换、退出登录',
    keywords: ['zh', 'dl', 'qh', '账号', '登录', '退出', 'cookie', 'bduss', '多账号'],
    onOpen: openSettingsAccount,
  ),
  SettingsSearchEntry(
    title: '自动签到与一键全签',
    section: '账号与内容',
    subtitle: 'mSign 批量签到、定时签到、失败重签、多账号全签、忽略电池优化',
    keywords: ['qd', 'zdqd', 'qq', 'dc', 'ht', '签到', '全签', '重签', '自动签到', '电池', '后台', '保活', '定时'],
    onOpen: openSettingsOkSign,
  ),
  SettingsSearchEntry(
    title: '屏蔽设置与内容过滤',
    section: '账号与内容',
    subtitle: '关键词/正则/用户/贴吧屏蔽、白名单、隐藏 IP 属地、低等级过滤、投票/推广/打分/抽奖过滤',
    keywords: ['pb', 'gl', 'hmd', 'bmd', 'ip', 'dj', 'tp', 'tg', 'df', 'cj', '屏蔽', '过滤', '黑名单', '白名单', '正则', '视频贴', '属地', '低等级', '投票', '推广', '带货', '打分', '抽奖', '净化'],
    onOpen: openSettingsBlock,
  ),
  SettingsSearchEntry(
    title: '隐藏 IP 属地',
    section: '屏蔽设置',
    subtitle: '在卡片、楼层、楼中楼与用户主页隐藏 IP 属地',
    keywords: ['ip', 'sd', 'yc', '属地', '归属地', '地区', '隐藏'],
    onOpen: openSettingsBlock,
  ),
  SettingsSearchEntry(
    title: '通知中心',
    section: '通知',
    subtitle: '回复、点赞与 @提到 未读提醒与自动检查频率',
    keywords: ['tz', 'xx', 'hf', 'dz', '通知', '消息', '回复', '点赞', '提到', '提醒', '横幅'],
    onOpen: openNoticeCenter,
  ),
  SettingsSearchEntry(
    title: '使用习惯',
    section: '偏好与系统',
    subtitle: '默认排序、已读变灰、无痕浏览、收藏默认只看楼主、剪贴板快跳、智能链接、原图策略',
    keywords: ['syxg', 'xg', 'wh', 'yd', 'sc', 'lz', 'jtb', 'lj', 'bz', 'sy', '习惯', '排序', '正序', '倒序', '原图', '无痕', '隐私', '已读', '变灰', '收藏', '只看楼主', '剪贴板', '外链', 'bilibili', 'bv', '水印', '返回手势', '顶栏', '底栏'],
    onOpen: openSettingsHabit,
  ),
  SettingsSearchEntry(
    title: '无痕浏览模式',
    section: '使用习惯',
    subtitle: '开启后不记录浏览历史、进吧记录、阅读进度与搜索历史',
    keywords: ['wh', 'ys', 'ls', '无痕', '隐私', '不记录', '历史'],
    onOpen: openSettingsHabit,
  ),
  SettingsSearchEntry(
    title: '收藏进贴默认只看楼主',
    section: '使用习惯',
    subtitle: '从收藏夹打开帖子时默认开启只看楼主（默认关闭）',
    keywords: ['sc', 'lz', 'zklz', '收藏', '只看楼主', '楼主'],
    onOpen: openSettingsHabit,
  ),
  SettingsSearchEntry(
    title: '剪贴板快跳与智能外链识别',
    section: '使用习惯',
    subtitle: '自动识别剪贴板贴吧链接与正文外链 / B站 BV、av 号',
    keywords: ['jtb', 'lj', 'bv', 'av', 'bl', '剪贴板', '贴吧链接', '快跳', '外链', 'b站', '哔哩哔哩'],
    onOpen: openSettingsHabit,
  ),
  SettingsSearchEntry(
    title: '更多设置',
    section: '偏好与系统',
    subtitle: '备份与恢复、默认打开贴吧链接、图片缓存清理、历史清理、HTTPS、内置浏览器',
    keywords: ['gd', 'bf', 'hf', 'hc', 'ls', 'llq', 'https', 'mrdk', '备份', '恢复', '导入', '导出', 'json', '缓存', '清理', '历史', '浏览器', 'webview', '默认打开', '深链'],
    onOpen: openSettingsMore,
  ),
  SettingsSearchEntry(
    title: '图片上传水印',
    section: '使用习惯',
    subtitle: '发图时选择无水印、用户名或贴吧名水印',
    keywords: ['sy', 'tp', 'sc', '水印', '上传', '图片水印'],
    onOpen: openSettingsHabit,
  ),
  SettingsSearchEntry(
    title: '自定义表情包',
    section: '使用习惯',
    subtitle: '新建表情分组、批量从相册导入与管理本地表情',
    keywords: ['zdy', 'bq', 'bqb', 'gt', '表情包', '表情', '梗图', '自定义表情'],
    onOpen: _openStickerManage,
  ),
  SettingsSearchEntry(
    title: '桌面图标',
    section: '外观与 MD Glass',
    subtitle: '切换液态蓝、白底反色、纯黑暗夜、Material 单色 4 套图标',
    keywords: ['zmtb', 'tb', 'icon', 'logo', '桌面图标', '图标', '换图标', '单色'],
    onOpen: openSettingsTheme,
  ),
  SettingsSearchEntry(
    title: '自定义阅读字体',
    section: '字体与字号',
    subtitle: '导入本地 TTF / OTF / TTC 字体文件并即时应用',
    keywords: ['zdyzt', 'zt', 'ttf', 'otf', 'ttc', '自定义字体', '字体导入'],
    onOpen: openSettingsFont,
  ),
  SettingsSearchEntry(
    title: '检查更新与关于',
    section: '偏好与系统',
    subtitle: '版本信息、GitHub Releases 更新与 GPL-3.0 开源许可',
    keywords: ['gx', 'gy', 'bb', '更新', '关于', '版本', '开源', 'license', 'gpl'],
    onOpen: openAbout,
  ),
];

List<SettingsSearchEntry> searchSettingsIndex(String query) {
  final q = query.trim();
  if (q.isEmpty) return const [];
  return [
    for (final entry in settingsSearchIndex)
      if (entry.matches(q)) entry,
  ];
}

void _openStickerManage(BuildContext context) {
  pushPage(context, const StickerManagePage());
}
