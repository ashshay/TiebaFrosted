import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'local_db.dart';
import 'settings.dart';
import 'store.dart';

enum BackupSection {
  settings('偏好设置'),
  blocks('屏蔽与白名单'),
  topForums('置顶贴吧'),
  remarks('吧友备注'),
  history('浏览历史'),
  searchHistory('搜索历史');

  const BackupSection(this.label);

  final String label;
}

enum BackupImportMode {
  merge('合并（保留现有）'),
  overwrite('覆盖（替换所选模块）');

  const BackupImportMode(this.label);

  final String label;
}

class BackupBundle {
  const BackupBundle({
    required this.schemaVersion,
    required this.exportedAt,
    this.settings = const {},
    this.blocks = const [],
    this.topForums = const [],
    this.remarks = const {},
    this.history = const [],
    this.searchHistory = const [],
  });

  final int schemaVersion;
  final String exportedAt;
  final Map<String, Object?> settings;
  final List<BlockRule> blocks;
  final List<String> topForums;
  final Map<String, String> remarks;
  final List<HistoryRecord> history;
  final List<String> searchHistory;

  bool hasSection(BackupSection section) => switch (section) {
    BackupSection.settings => settings.isNotEmpty,
    BackupSection.blocks => blocks.isNotEmpty,
    BackupSection.topForums => topForums.isNotEmpty,
    BackupSection.remarks => remarks.isNotEmpty,
    BackupSection.history => history.isNotEmpty,
    BackupSection.searchHistory => searchHistory.isNotEmpty,
  };

  int countOf(BackupSection section) => switch (section) {
    BackupSection.settings => settings.length,
    BackupSection.blocks => blocks.length,
    BackupSection.topForums => topForums.length,
    BackupSection.remarks => remarks.length,
    BackupSection.history => history.length,
    BackupSection.searchHistory => searchHistory.length,
  };
}

/// 脱敏备份与恢复服务：采用严格白名单导出，**永不**导出账号、BDUSS、STOKEN、Cookie 或 tbs。
abstract final class BackupService {
  static const int currentSchemaVersion = 1;

  /// 允许导出与导入的 SharedPreferences 键白名单。
  static const Set<String> safeSettingKeys = {
    'ui_style',
    'pure_black',
    'contrast_level',
    'm3_color_style',
    'dark_mode',
    'accent_color',
    'accent_palette',
    'background_blur',
    'background_monet',
    'color_style',
    'liquid_glass',
    'corner_scale',
    'reduce_motion',
    'top_bar_glass_edge',
    'dock_glass_style',
    'dock_frost_amount',
    'dock_refraction_amount',
    'dock_layout',
    'blur_effects',
    'font_scale',
    'font_tuning',
    'line_height_scale',
    'status_side_padding',
    'feed_image_size',
    'tablet_layout',
    'load_origin_image',
    'incognito_mode',
    'dim_read_threads',
    'hide_ip_address',
    'show_both_username_and_nickname',
    'show_thread_abstract',
    'show_single_line_title',
    'hide_forum_sort_tip',
    'confirm_before_like',
    'quick_switch_account',
    'post_or_reply_warning',
    'private_message_warning',
    'profile_tab_avatar',
    'hide_reply',
    'hide_media',
    'hide_feed_entry',
    'card_header_forum_first',
    'hide_reply_composer',
    'forum_list_single',
    'forum_sort_mode',
    'recent_emoticons',
    'comment_style',
    'comment_spacing',
    'swipe_switch_feed',
    'auto_hide_bars',
    'auto_hide_bottom_bar',
    'keep_top_bar',
    'comment_default_sort',
    'home_show_history_forum',
    'use_webview',
    'predictive_back',
    'start_tab',
    'dock_tabs',
    'default_feed_tab',
    'feed_auto_refresh_minutes',
    'enable_block',
    'block_video_thread',
    'min_post_level',
    'block_poll_thread',
    'block_goods_thread',
    'block_score_thread',
    'block_lottery_thread',
    'auto_sign',
    'auto_sign_hour',
    'auto_sign_minute',
    'oksign_use_official',
    'notify_replies',
    'notify_likes',
    'notify_at',
    'notify_banner',
    'notify_system',
    'notify_interval',
    'default_sort_type',
    'use_https',
    'store_default_see_lz',
    'clipboard_quick_jump',
    'smart_text_links',
    'pic_watermark_type',
  };

  /// 绝不允许出现在备份文件中的敏感键特征。
  static bool _isForbiddenKey(String key) {
    final lower = key.toLowerCase();
    return lower.contains('bduss') ||
        lower.contains('stoken') ||
        lower.contains('cookie') ||
        lower.contains('account') ||
        lower.contains('notice_state') ||
        lower == 'tbs' ||
        lower == 'zid';
  }

  static Future<String> exportJson({
    required SharedPreferences prefs,
    required LocalDb db,
    required FrostedStore store,
    Set<BackupSection> sections = const {
      BackupSection.settings,
      BackupSection.blocks,
      BackupSection.topForums,
      BackupSection.remarks,
    },
  }) async {
    final outSettings = <String, Object?>{};
    if (sections.contains(BackupSection.settings)) {
      for (final key in safeSettingKeys) {
        if (_isForbiddenKey(key)) continue;
        final val = prefs.get(key);
        if (val == null) continue;
        if (val is bool || val is int || val is double || val is String) {
          outSettings[key] = val;
        } else if (val is List<String>) {
          outSettings[key] = val;
        }
      }
    }

    final blocks = sections.contains(BackupSection.blocks)
        ? [
            for (final b in await db.getBlocks())
              {
                'type': b.type.index,
                'value': b.value,
                'label': b.label,
                'is_regex': b.isRegex,
                'is_whitelist': b.isWhitelist,
                'created_at': b.createdAt,
              },
          ]
        : const <Map<String, Object?>>[];

    final topForums = sections.contains(BackupSection.topForums)
        ? (await db.getTopForums()).toList()
        : const <String>[];

    final remarks = sections.contains(BackupSection.remarks)
        ? Map<String, String>.from(store.remarks)
        : const <String, String>{};

    final history = sections.contains(BackupSection.history)
        ? [
            for (final h in await db.getHistory(limit: 500))
              {
                'type': h.type,
                'item_id': h.itemId,
                'title': h.title,
                'subtitle': h.subtitle,
                'avatar': h.avatar,
                'extra': h.extra,
                'timestamp': h.timestamp,
              },
          ]
        : const <Map<String, Object?>>[];

    final searchHistory = sections.contains(BackupSection.searchHistory)
        ? await db.getSearchHistory(limit: 100)
        : const <String>[];

    final payload = <String, Object?>{
      'schemaVersion': currentSchemaVersion,
      'app': 'TiebaFrosted',
      'exportedAt': DateTime.now().toIso8601String(),
      'settings': outSettings,
      'blocks': blocks,
      'topForums': topForums,
      'remarks': remarks,
      'history': history,
      'searchHistory': searchHistory,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  static BackupBundle parseJson(String raw) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException('备份文件不是有效的 JSON 对象');
    }
    final version = (decoded['schemaVersion'] as num?)?.toInt() ?? 0;
    if (version <= 0 || version > currentSchemaVersion) {
      throw FormatException('不支持的备份版本：v$version');
    }

    final settingsMap = <String, Object?>{};
    final rawSettings = decoded['settings'];
    if (rawSettings is Map) {
      for (final entry in rawSettings.entries) {
        final key = entry.key.toString();
        if (!safeSettingKeys.contains(key) || _isForbiddenKey(key)) continue;
        final val = entry.value;
        if (val is bool || val is int || val is double || val is String) {
          settingsMap[key] = val;
        } else if (val is List) {
          settingsMap[key] = [for (final item in val) item.toString()];
        }
      }
    }

    final blocks = <BlockRule>[];
    final rawBlocks = decoded['blocks'];
    if (rawBlocks is List) {
      for (final item in rawBlocks) {
        if (item is! Map) continue;
        final val = (item['value'] ?? '').toString().trim();
        if (val.isEmpty) continue;
        final typeIdx = ((item['type'] as num?)?.toInt() ?? 0).clamp(
          0,
          BlockRuleType.values.length - 1,
        );
        final isRegex = item['is_regex'] == true || item['is_regex'] == 1;
        final isWhitelist =
            item['is_whitelist'] == true || item['is_whitelist'] == 1;
        blocks.add(
          BlockRule(
            type: BlockRuleType.values[typeIdx],
            value: val,
            label: (item['label'] ?? '').toString().trim(),
            isRegex: isRegex,
            isWhitelist: isWhitelist,
            createdAt:
                (item['created_at'] as num?)?.toInt() ??
                DateTime.now().millisecondsSinceEpoch,
          ),
        );
      }
    }

    final topForums = <String>[];
    final rawTop = decoded['topForums'];
    if (rawTop is List) {
      for (final item in rawTop) {
        final name = item.toString().trim();
        if (name.isNotEmpty && !topForums.contains(name)) topForums.add(name);
      }
    }

    final remarks = <String, String>{};
    final rawRemarks = decoded['remarks'];
    if (rawRemarks is Map) {
      for (final entry in rawRemarks.entries) {
        final uid = entry.key.toString().trim();
        final r = entry.value?.toString().trim() ?? '';
        if (uid.isNotEmpty && r.isNotEmpty) remarks[uid] = r;
      }
    }

    final history = <HistoryRecord>[];
    final rawHistory = decoded['history'];
    if (rawHistory is List) {
      for (final item in rawHistory) {
        if (item is! Map) continue;
        final id = (item['item_id'] ?? '').toString().trim();
        if (id.isEmpty) continue;
        history.add(
          HistoryRecord(
            type: (item['type'] as num?)?.toInt() ?? 2,
            itemId: id,
            title: (item['title'] ?? '').toString(),
            subtitle: (item['subtitle'] ?? '').toString(),
            avatar: (item['avatar'] ?? '').toString(),
            extra: (item['extra'] ?? '').toString(),
            timestamp: (item['timestamp'] as num?)?.toInt() ?? 0,
          ),
        );
      }
    }

    final searchHistory = <String>[];
    final rawSearch = decoded['searchHistory'];
    if (rawSearch is List) {
      for (final item in rawSearch) {
        final q = item.toString().trim();
        if (q.isNotEmpty && !searchHistory.contains(q)) searchHistory.add(q);
      }
    }

    return BackupBundle(
      schemaVersion: version,
      exportedAt: (decoded['exportedAt'] ?? '').toString(),
      settings: settingsMap,
      blocks: blocks,
      topForums: topForums,
      remarks: remarks,
      history: history,
      searchHistory: searchHistory,
    );
  }

  static Future<int> applyBackup({
    required BackupBundle bundle,
    required SharedPreferences prefs,
    required FrostedSettings settings,
    required LocalDb db,
    required FrostedStore store,
    required BackupImportMode mode,
    required Set<BackupSection> sections,
  }) async {
    var appliedCount = 0;

    if (sections.contains(BackupSection.settings) &&
        bundle.settings.isNotEmpty) {
      for (final entry in bundle.settings.entries) {
        final key = entry.key;
        if (!safeSettingKeys.contains(key) || _isForbiddenKey(key)) continue;
        final val = entry.value;
        if (val is bool) {
          await prefs.setBool(key, val);
        } else if (val is int) {
          await prefs.setInt(key, val);
        } else if (val is double) {
          await prefs.setDouble(key, val);
        } else if (val is String) {
          await prefs.setString(key, val);
        } else if (val is List<String>) {
          await prefs.setStringList(key, val);
        } else {
          continue;
        }
        appliedCount++;
      }
      await settings.reloadFromDisk();
    }

    if (sections.contains(BackupSection.blocks) && bundle.blocks.isNotEmpty) {
      if (mode == BackupImportMode.overwrite) {
        final existing = await db.getBlocks();
        for (final r in existing) {
          await db.deleteBlock(r.id);
        }
      }
      for (final r in bundle.blocks) {
        await store.addBlockRule(
          type: r.type,
          value: r.value,
          label: r.label,
          isRegex: r.isRegex,
          isWhitelist: r.isWhitelist,
        );
        appliedCount++;
      }
    }

    if (sections.contains(BackupSection.topForums) &&
        bundle.topForums.isNotEmpty) {
      if (mode == BackupImportMode.overwrite) {
        for (final old in await db.getTopForums()) {
          await db.setTopForum(old, false);
        }
      }
      for (final f in bundle.topForums) {
        await db.setTopForum(f, true);
        appliedCount++;
      }
    }

    if (sections.contains(BackupSection.remarks) && bundle.remarks.isNotEmpty) {
      if (mode == BackupImportMode.overwrite) {
        for (final uidStr in store.remarks.keys.toList()) {
          final uid = int.tryParse(uidStr) ?? 0;
          if (uid > 0) await store.setRemark(uid: uid, remark: '');
        }
      }
      for (final entry in bundle.remarks.entries) {
        final uid = int.tryParse(entry.key) ?? 0;
        if (uid > 0) {
          await store.setRemark(uid: uid, remark: entry.value);
          appliedCount++;
        }
      }
    }

    if (sections.contains(BackupSection.history) && bundle.history.isNotEmpty) {
      if (mode == BackupImportMode.overwrite) {
        await db.clearHistory();
      }
      for (final h in bundle.history.reversed) {
        await db.upsertHistory(h);
        appliedCount++;
      }
    }

    if (sections.contains(BackupSection.searchHistory) &&
        bundle.searchHistory.isNotEmpty) {
      if (mode == BackupImportMode.overwrite) {
        await db.clearSearchHistory();
      }
      for (final q in bundle.searchHistory.reversed) {
        await db.addSearchHistory(q);
        appliedCount++;
      }
    }

    await store.init();
    return appliedCount;
  }
}
