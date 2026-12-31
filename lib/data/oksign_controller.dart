import 'package:flutter/foundation.dart';

/// 一键签到（单账号 / 全部账号）的全局共享进度与并发锁。
///
/// 统一首页悬浮按钮、动态页顶栏图标与设置页的运行状态：
/// - 防止从不同入口同时并发发起两轮签到；
/// - 任一入口发起后，首页按钮立刻切成进度环，设置页同步显示实时进度；
/// - 签到途中再次点击首页按钮时弹出实时进度气泡弹窗。
class OkSignController extends ChangeNotifier {
  bool _running = false;
  bool _isAllAccounts = false;
  int _accountIndex = 0;
  int _accountCount = 0;
  String _accountName = '';
  int _current = 0;
  int _total = 0;
  String _forum = '';
  String _status = '';
  String _lastSummary = '';

  bool get running => _running;
  bool get isAllAccounts => _isAllAccounts;
  int get accountIndex => _accountIndex;
  int get accountCount => _accountCount;
  String get accountName => _accountName;
  int get current => _current;
  int get total => _total;
  String get forum => _forum;
  String get status => _status;
  String get lastSummary => _lastSummary;

  /// 当前贴吧完成进度（0–1）；总数未知时返回 null（显示不确定转圈）。
  double? get progress =>
      _total > 0 ? (_current / _total).clamp(0.0, 1.0) : null;

  /// 通知栏与进度弹窗使用的分组标题。
  String get headline {
    if (_isAllAccounts && _accountCount > 0) {
      return '全部签到 [$_accountIndex/$_accountCount]';
    }
    return _isAllAccounts ? '全部签到' : '一键签到';
  }

  /// 供按钮 tooltip 与进度气泡使用的单行摘要。
  String get summaryLine {
    if (!_running) {
      return _lastSummary.isNotEmpty ? _lastSummary : '一键签到';
    }
    final parts = <String>[
      headline,
      if (_isAllAccounts && _accountName.isNotEmpty) _accountName,
      if (_total > 0) '$_current/$_total',
      if (_forum.isNotEmpty) _forum,
    ];
    return parts.join(' · ');
  }

  /// 尝试抢占并发锁开始新一轮签到；若已在运行则返回 `false`。
  bool tryStart({required bool allAccounts, int accountCount = 1}) {
    if (_running) return false;
    _running = true;
    _isAllAccounts = allAccounts;
    _accountIndex = allAccounts ? 1 : 0;
    _accountCount = allAccounts ? accountCount : 1;
    _accountName = '';
    _current = 0;
    _total = 0;
    _forum = '';
    _status = allAccounts ? '正在为全部账号签到…' : '正在获取关注贴吧列表…';
    notifyListeners();
    return true;
  }

  void update({
    int? accountIndex,
    int? accountCount,
    String? accountName,
    required int current,
    required int total,
    required String forum,
    required String status,
  }) {
    if (!_running) return;
    if (accountIndex != null) _accountIndex = accountIndex;
    if (accountCount != null) _accountCount = accountCount;
    if (accountName != null) _accountName = accountName;
    _current = current;
    _total = total;
    _forum = forum;
    _status = status;
    notifyListeners();
  }

  void finish(String summary) {
    _running = false;
    _lastSummary = summary;
    _status = summary;
    notifyListeners();
  }
}

final okSignController = OkSignController();
