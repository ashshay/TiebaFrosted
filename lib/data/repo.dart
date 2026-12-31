import 'dart:io';

import '../core/html_text.dart';
import 'api.dart';
import 'cookie_vault.dart';
import 'local_db.dart';
import 'media_saver.dart';
import 'models.dart';
import 'native_channels.dart';
import 'settings.dart';
import 'store.dart';

/// 业务仓库：聚合网络接口、屏蔽规则、本地历史/草稿与写操作封装。
class TiebaRepo {
  TiebaRepo({
    required this.api,
    required this.store,
    required this.settings,
    required this.db,
    required this.mediaSaver,
  });

  final TiebaApi api;
  final FrostedStore store;
  final FrostedSettings settings;
  final LocalDb db;
  final MediaSaver mediaSaver;

  bool get isLoggedIn => store.isLoggedIn;
  AccountRecord? get currentAccount => store.currentAccount;

  Future<void> syncDevice() async {
    try {
      await api.syncDevice();
    } on Object {
      // 同步失败不影响正常浏览
    }
  }

  List<TiebaThread> filterThreads(List<TiebaThread> list) {
    final hasTypeFilter =
        settings.blockVideoThread ||
        settings.blockPollThread ||
        settings.blockGoodsThread ||
        settings.blockScoreThread ||
        settings.blockLotteryThread;
    if (!settings.enableBlock && !hasTypeFilter) return list;
    return [
      for (final t in list)
        if (!_isThreadBlocked(t)) t,
    ];
  }

  bool _isThreadBlocked(TiebaThread t) {
    if (settings.blockVideoThread && t.video != null) return true;
    if (settings.blockPollThread && t.isPollThread) return true;
    if (settings.blockGoodsThread && t.isGoodsOrMarketingThread) return true;
    if (settings.blockScoreThread && t.isScoreThread) return true;
    if (settings.blockLotteryThread && t.isLotteryThread) return true;
    if (!settings.enableBlock) return false;
    return store.shouldBlock(
      text: '${t.displayTitle} ${t.abstractText}',
      userName: t.author.displayName,
      userUid: t.author.id > 0 ? '${t.author.id}' : '',
      forumName: t.forumName,
    );
  }

  bool _isBelowMinLevel(TiebaUser author, {int lzUserId = 0}) {
    final minLevel = settings.minPostLevel;
    if (minLevel <= 0) return false;
    if (author.levelId <= 0 || author.levelId >= minLevel) return false;
    if (lzUserId > 0 && author.id == lzUserId) return false;
    if (store.isUserWhitelisted(
      userName: author.displayName,
      userUid: author.id > 0 ? '${author.id}' : '',
    )) {
      return false;
    }
    return true;
  }

  List<TiebaPost> filterPosts(List<TiebaPost> list, {int lzUserId = 0}) {
    if (!settings.enableBlock && settings.minPostLevel <= 0) return list;
    final out = <TiebaPost>[];
    for (final p in list) {
      if (p.floor > 1 && _isBelowMinLevel(p.author, lzUserId: lzUserId)) {
        continue;
      }
      if (settings.enableBlock) {
        final bodyText = richTextToPlainText(p.content);
        final combined = p.title.isEmpty ? bodyText : '${p.title} $bodyText';
        if (store.shouldBlock(
          text: combined,
          userName: p.author.displayName,
          userUid: p.author.id > 0 ? '${p.author.id}' : '',
        )) {
          continue;
        }
      }
      if (p.subPosts.isNotEmpty) {
        final filteredSubs = filterSubPosts(p.subPosts, lzUserId: lzUserId);
        if (filteredSubs.length != p.subPosts.length) {
          out.add(p.copyWith(subPosts: filteredSubs));
          continue;
        }
      }
      out.add(p);
    }
    return out;
  }

  List<TiebaSubPost> filterSubPosts(
    List<TiebaSubPost> list, {
    int lzUserId = 0,
  }) {
    if ((!settings.enableBlock && settings.minPostLevel <= 0) || list.isEmpty) {
      return list;
    }
    return [
      for (final sp in list)
        if (!_isBelowMinLevel(sp.author, lzUserId: lzUserId) &&
            (!settings.enableBlock ||
                !store.shouldBlock(
                  text: richTextToPlainText(sp.content),
                  userName: sp.author.displayName,
                  userUid: sp.author.id > 0 ? '${sp.author.id}' : '',
                )))
          sp,
    ];
  }

  // ---- Feeds ----

  Future<List<FollowedForum>> getFollowedForums({bool applyPins = true}) async {
    final list = await api.followedForums();
    return sortFollowedForums(list, applyPins ? store.topForums : const {});
  }

  static const int _personalizedRefreshBatches = 3;
  static const int _concernRefreshPages = 2;

  /// 获取个性化推荐流。
  ///
  /// 贴吧服务端 `excellent/personalized` 会忽略较大的 `page_thread_count`，
  /// 单次请求稳定只回约 11–12 条；刷新时并发拉取 3 批并按 `effectiveId` 去重，
  /// 将单次刷新条数提升至约 25–30 条，且任一批成功即正常返回。
  Future<List<TiebaThread>> getPersonalized({
    int loadType = 1,
    int page = 1,
  }) async {
    if (loadType != 1 || _personalizedRefreshBatches <= 1) {
      final res = await api.personalized(loadType: loadType, page: page);
      return filterThreads(res.threads);
    }
    Object? firstError;
    StackTrace? firstStack;
    final futures = [
      for (var i = 0; i < _personalizedRefreshBatches; i++)
        api
            .personalized(loadType: loadType, page: page + i)
            .then<PersonalizedPageResult?>((res) => res)
            .catchError((Object error, StackTrace stack) {
              firstError ??= error;
              firstStack ??= stack;
              return null;
            }),
    ];
    final results = await Future.wait(futures);
    final merged = <TiebaThread>[];
    final seen = <int>{};
    var anyOk = false;
    for (final res in results) {
      if (res == null) continue;
      anyOk = true;
      for (final thread in res.threads) {
        if (seen.add(thread.effectiveId)) {
          merged.add(thread);
        }
      }
    }
    if (!anyOk && firstError != null) {
      Error.throwWithStackTrace(firstError!, firstStack ?? StackTrace.current);
    }
    return filterThreads(merged);
  }

  /// 上报推荐流「不感兴趣」负反馈；未登录时由调用方直接本地隐藏即可。
  Future<void> submitDislike({
    required int threadId,
    int? forumId,
    required List<TiebaDislikeReason> reasons,
    int? clickTimeMs,
  }) => api.submitDislike(
    threadId: threadId,
    forumId: forumId,
    reasons: reasons,
    clickTimeMs: clickTimeMs,
  );

  Future<ConcernPageResult> getConcernFeed({
    String pageTag = '',
    int lastRequestUnix = 0,
    int loadType = 1,
  }) async {
    final first = await api.userLikeFeed(
      pageTag: pageTag,
      lastRequestUnix: lastRequestUnix,
      loadType: loadType,
    );
    if (loadType != 1 ||
        pageTag.isNotEmpty ||
        !first.hasMore ||
        first.threads.isEmpty) {
      return ConcernPageResult(
        threads: filterThreads(first.threads),
        pageTag: first.pageTag,
        hasMore: first.hasMore,
        requestUnix: first.requestUnix,
      );
    }
    final merged = <TiebaThread>[];
    final seen = <int>{};
    for (final thread in first.threads) {
      if (seen.add(thread.effectiveId)) merged.add(thread);
    }
    var currentTag = first.pageTag;
    var currentUnix = first.requestUnix;
    var hasMore = first.hasMore;
    for (var i = 1; i < _concernRefreshPages && hasMore; i++) {
      if (currentTag.isEmpty && currentUnix == 0) break;
      try {
        final next = await api.userLikeFeed(
          pageTag: currentTag,
          lastRequestUnix: currentUnix,
          loadType: 2,
        );
        if (next.threads.isEmpty) {
          hasMore = false;
          break;
        }
        for (final thread in next.threads) {
          if (seen.add(thread.effectiveId)) merged.add(thread);
        }
        currentTag = next.pageTag;
        currentUnix = next.requestUnix;
        hasMore = next.hasMore;
      } on Object {
        break;
      }
    }
    return ConcernPageResult(
      threads: filterThreads(merged),
      pageTag: currentTag,
      hasMore: hasMore,
      requestUnix: currentUnix,
    );
  }

  Future<HotThreadPageResult> getHotThreads({
    String tabCode = 'all',
    String tabId = '1',
  }) async {
    final res = await api.hotThreadList(tabCode: tabCode, tabId: tabId);
    return HotThreadPageResult(
      topics: res.topics,
      threads: filterThreads(res.threads),
      tabs: res.tabs,
    );
  }

  Future<List<HotTopicItem>> getHotTopics() => api.topicList();

  Future<HotTopicDetailResult> getHotTopicDetail({
    required int topicId,
    required String topicName,
    int page = 1,
    int offset = 0,
    String lastId = '',
  }) => api.topicDetail(
    topicId: topicId,
    topicName: topicName,
    page: page,
    offset: offset,
    lastId: lastId,
  );

  // ---- Forum ----

  Future<ForumPageResult> getForumPage({
    required String forumName,
    int page = 1,
    int loadType = 1,
    int sortType = 0,
    int? goodClassifyId,
  }) async {
    final res = await api.frsPage(
      forumName: forumName,
      page: page,
      loadType: loadType,
      sortType: sortType,
      goodClassifyId: goodClassifyId,
    );
    if (!settings.incognitoMode && page == 1 && res.forum.name.isNotEmpty) {
      store.recordForumHistory(
        forumName: res.forum.name,
        avatar: res.forum.avatar,
      );
    }
    await _absorbTbs(res.tbs);
    return ForumPageResult(
      forum: res.forum,
      page: res.page,
      threads: filterThreads(res.threads),
      threadIds: res.threadIds,
      tabs: res.tabs,
      navTabs: res.navTabs,
      tbs: res.tbs,
    );
  }

  Future<List<TiebaThread>> getForumThreadsByIds({
    required int forumId,
    required String forumName,
    required List<int> threadIds,
    int page = 1,
    int sortType = 0,
  }) async {
    final list = await api.frsThreadList(
      forumId: forumId,
      forumName: forumName,
      threadIds: threadIds,
      page: page,
      sortType: sortType,
    );
    return filterThreads(list);
  }

  /// 吧内分区（红框里的「吧友互助 / 交流专区」等）的一页帖子。
  Future<ForumTabThreadResult> getForumTabThreads({
    required int forumId,
    required ForumTab tab,
    int sortType = -1,
    int page = 1,
    int lastThreadId = 0,
  }) async {
    final res = await api.forumTabThreads(
      forumId: forumId,
      tab: tab,
      sortType: sortType,
      page: page,
      lastThreadId: lastThreadId,
    );
    return ForumTabThreadResult(
      threads: [
        for (final t in filterThreads(res.threads))
          if (t.tabName.trim().isEmpty && tab.tabName.isNotEmpty)
            t.copyWith(
              tabId: t.tabId > 0 ? t.tabId : tab.tabId,
              tabName: tab.tabName,
            )
          else
            t,
      ],
      hasMore: res.hasMore,
      lastThreadId: res.lastThreadId,
      sortType: res.sortType,
    );
  }

  Future<ForumDetailInfo> getForumDetail(int forumId) =>
      api.forumDetail(forumId);

  Future<ForumRuleDetailInfo> getForumRule(int forumId) =>
      api.forumRuleDetail(forumId);

  Future<void> toggleLikeForum({
    required int forumId,
    required String forumName,
    required bool like,
    String? tbsOverride,
  }) => _write(
    (tbs) => api.toggleLikeForum(
      forumId: forumId,
      forumName: forumName,
      like: like,
      tbsOverride: tbs,
    ),
    tbsOverride: tbsOverride,
  );

  Future<SignResult> signForum({
    required int forumId,
    required String forumName,
    String? tbsOverride,
  }) => _write(
    (tbs) => api.signForum(
      forumId: forumId,
      forumName: forumName,
      tbsOverride: tbs,
    ),
    tbsOverride: tbsOverride,
  );

  /// 一键全签：优先尝试 mSign 批量签到，剩余未签逐吧低频签到并实时汇报进度。
  ///
  /// 传入 [forumsOverride] 时仅签到指定贴吧（用于「失败项单独重签」）。
  Future<
    ({
      int total,
      int signed,
      int skipped,
      int failed,
      List<FollowedForum> failedForums,
    })
  > okSignAll({
    List<FollowedForum>? forumsOverride,
    void Function(int current, int total, String forumName, String status)?
        onProgress,
    TiebaApi? apiOverride,
    bool persistFailed = true,
  }) async {
    final targetApi = apiOverride ?? api;
    final forums = forumsOverride ??
        sortFollowedForums(await targetApi.followedForums(), store.topForums);
    final unsigned = forumsOverride != null
        ? forums
        : forums.where((f) => !f.isSign).toList();
    final skipped = forums.length - unsigned.length;
    if (unsigned.isEmpty) {
      if (persistFailed) await settings.setOkSignLastFailed(const []);
      return (
        total: forums.length,
        signed: 0,
        skipped: skipped,
        failed: 0,
        failedForums: const <FollowedForum>[],
      );
    }

    var signed = 0;
    var failed = 0;
    final failedForums = <FollowedForum>[];
    final remaining = <FollowedForum>[];

    if (forumsOverride == null && settings.okSignUseOfficial) {
      final eligible = unsigned.where((f) => f.levelId >= 7).toList();
      if (eligible.isNotEmpty) {
        try {
          onProgress?.call(0, unsigned.length, '批量一键签到', '请求 mSign...');
          final mCount = await targetApi.mSignForums(
            eligible.map((e) => e.forumId).toList(),
          );
          signed += mCount;
          if (mCount < eligible.length) {
            remaining.addAll(unsigned);
          } else {
            remaining.addAll(unsigned.where((f) => f.levelId < 7));
          }
        } on Object {
          remaining.addAll(unsigned);
        }
      } else {
        remaining.addAll(unsigned);
      }
    } else {
      remaining.addAll(unsigned);
    }

    var idx = 0;
    for (final f in remaining) {
      idx++;
      onProgress?.call(idx, remaining.length, f.forumName, '签到中...');
      try {
        await targetApi.signForum(forumId: f.forumId, forumName: f.forumName);
        signed++;
        onProgress?.call(idx, remaining.length, f.forumName, '成功');
      } on TiebaApiException catch (e) {
        if (e.code == 160002 || e.message.contains('已签')) {
          signed++;
          onProgress?.call(idx, remaining.length, f.forumName, '已签到');
        } else {
          failed++;
          failedForums.add(f);
          onProgress?.call(idx, remaining.length, f.forumName, e.message);
        }
      } on Object catch (e) {
        failed++;
        failedForums.add(f);
        onProgress?.call(idx, remaining.length, f.forumName, '$e');
      }
      if (idx < remaining.length) {
        await Future<void>.delayed(const Duration(milliseconds: 900));
      }
    }

    if (persistFailed) {
      await settings.setOkSignLastFailed([
        for (final f in failedForums)
          {
            'forumId': f.forumId,
            'forumName': f.forumName,
            'levelId': f.levelId,
          },
      ]);
    }

    return (
      total: forums.length,
      signed: signed,
      skipped: skipped,
      failed: failed,
      failedForums: failedForums,
    );
  }

  /// 多账号依次一键签到：为每个账号创建独立凭据视图，**不切换**当前界面会话。
  Future<
    List<
      ({
        String accountName,
        int total,
        int signed,
        int skipped,
        int failed,
        String? error,
      })
    >
  > okSignAllAccounts({
    void Function(
      int accountIndex,
      int accountCount,
      String accountName,
      String forumName,
      String status,
    )? onProgress,
    void Function(
      int accountIndex,
      int accountCount,
      String accountName,
      int forumCurrent,
      int forumTotal,
      String forumName,
      String status,
    )? onForumProgress,
  }) async {
    final accounts = [
      for (final a in store.accounts)
        if (a.bduss.isNotEmpty) a,
    ];
    final results = <
      ({
        String accountName,
        int total,
        int signed,
        int skipped,
        int failed,
        String? error,
      })
    >[];
    for (var i = 0; i < accounts.length; i++) {
      final acc = accounts[i];
      final name = acc.displayName.isNotEmpty ? acc.displayName : acc.uid;
      final scopedApi = TiebaApi(
        dio: api.rawDio,
        device: api.device,
        credentialProvider: () => (
          bduss: acc.bduss,
          stoken: acc.stoken,
          tbs: acc.tbs,
          uid: acc.uid,
          zid: acc.zid,
          webCookie: acc.cookie,
        ),
      );
      try {
        final r = await okSignAll(
          apiOverride: scopedApi,
          persistFailed: acc.uid == store.activeUid,
          onProgress: (cur, total, forum, status) {
            onProgress?.call(i + 1, accounts.length, name, forum, status);
            onForumProgress?.call(
              i + 1,
              accounts.length,
              name,
              cur,
              total,
              forum,
              status,
            );
          },
        );
        results.add((
          accountName: name,
          total: r.total,
          signed: r.signed,
          skipped: r.skipped,
          failed: r.failed,
          error: null,
        ));
      } on Object catch (e) {
        results.add((
          accountName: name,
          total: 0,
          signed: 0,
          skipped: 0,
          failed: 0,
          error: '$e',
        ));
      }
    }
    return results;
  }

  // ---- Thread & SubPosts ----

  Future<ThreadPageResult> getThreadPage({
    required int threadId,
    int page = 1,
    int postId = 0,
    bool seeLz = false,
    int sortType = 0,
    bool back = false,
    int forumId = 0,
    int lastPid = 0,
    bool mark = false,
    int jumpFloorNum = 0,
    bool recordHistory = true,
  }) async {
    final res = await api.pbPage(
      threadId: threadId,
      page: page,
      postId: postId,
      seeLz: seeLz,
      sortType: sortType,
      back: back,
      forumId: forumId,
      lastPid: lastPid,
      mark: mark,
      jumpFloorNum: jumpFloorNum,
    );
    if (recordHistory &&
        !settings.incognitoMode &&
        page == 1 &&
        res.thread.effectiveId > 0) {
      store.recordThreadHistory(
        threadId: res.thread.effectiveId,
        title: res.thread.displayTitle,
        forumName: res.forum.name.isNotEmpty
            ? res.forum.name
            : res.thread.forumName,
        avatar: res.thread.author.portrait,
      );
    }
    await _absorbTbs(res.tbs);
    final lzUid = res.firstFloorPost?.author.id ?? res.thread.author.id;
    return ThreadPageResult(
      thread: res.thread,
      forum: res.forum,
      page: res.page,
      firstFloorPost: res.firstFloorPost,
      posts: filterPosts(res.posts, lzUserId: lzUid),
      sortOptions: res.sortOptions,
      sortType: res.sortType,
      tbs: res.tbs,
      hasFloor: res.hasFloor,
    );
  }

  Future<SubPostsPageResult> getSubPosts({
    required int threadId,
    required int postId,
    int subPostId = 0,
    int page = 1,
    int forumId = 0,
  }) async {
    final res = await api.pbFloor(
      threadId: threadId,
      postId: postId,
      subPostId: subPostId,
      page: page,
      forumId: forumId,
    );
    return SubPostsPageResult(
      post: res.post,
      subPosts: filterSubPosts(
        res.subPosts,
        lzUserId: res.thread?.author.id ?? 0,
      ),
      page: res.page,
      forum: res.forum,
      thread: res.thread,
    );
  }

  // ---- Likes / Store / Reply / Post / Vote ----

  /// 最近一次写操作失败的现场信息（只记「字段在不在」，不含内容），
  /// 供用户在账号页自取，便于定位「凭据看着齐全、服务端仍判未登录」。
  String lastWriteDiagnostic = '';

  /// 最近一次 `/c/s/login` 自检结果：判断 BDUSS 本身是否还活着。
  String sessionCheck = '未检查';

  /// 包一层写调用：发请求前先补齐登录凭据，遇到登录态错误时自愈一次再重试。
  ///
  /// 贴吧的写接口（回帖、发帖、收藏、点赞、签到…）都要求 BDUSS + STOKEN + tbs
  /// 齐全；tbs 会随会话过期，STOKEN 也可能被抓错（网页登录那份只对网页有效），
  /// 所以失败后先按贴吧域名的 Cookie 纠一次再重试，比直接把错误丢给用户有用。
  /// 重试时丢掉调用方从帖子页带下来的旧 tbs，改用刚刷新到的账号 tbs。
  Future<T> _write<T>(
    Future<T> Function(String? tbsOverride) run, {
    String? tbsOverride,
    bool refreshTbsFirst = false,
  }) async {
    await ensureWritableSession();
    // 发贴 / 回贴前重取一次 tbs：从帖子页带下来的那份可能早已过期，服务端会先
    // 收下请求再按风控丢掉，表现就是「提示成功、帖子里却没有」。
    var refreshed = false;
    if (refreshTbsFirst) refreshed = await _refreshTbsQuietly();
    // 刷新成功就别再用页面带来的旧 tbs，否则刷新等于白做。
    final inherited = (!refreshed && tbsOverride != null && tbsOverride.isNotEmpty)
        ? tbsOverride
        : null;
    try {
      return await run(inherited);
    } on TiebaApiException catch (e) {
      if (!e.isLoginFailure) rethrow;
      final healed = await _refreshSession();
      if (!healed) throw _sessionBroken(e);
      try {
        return await run(null);
      } on TiebaApiException catch (retryError) {
        if (!retryError.isLoginFailure) rethrow;
        throw _sessionBroken(retryError);
      }
    }
  }

  /// 只用 `/c/s/login` 换一份新 tbs；失败就算了，别因为刷新不成而挡住发送。
  Future<bool> _refreshTbsQuietly() async {
    final acc = store.currentAccount;
    if (acc == null || acc.bduss.isEmpty) return false;
    try {
      final info = await api.verifyLogin(
        bduss: acc.bduss,
        stoken: acc.stoken,
      );
      if (info.tbs.isEmpty) return false;
      await _absorbTbs(info.tbs);
      return true;
    } on Object {
      // 沿用现有 tbs
      return false;
    }
  }

  /// 把服务端那句笼统的「用户未登录或登录失败」换成能照着做的提示。
  ///
  /// 提示里带上「凭据齐不齐」这一层信息：齐了还失败说明是会话被服务端判死
  /// （多半得清 Cookie 重登），不齐则直接指出缺哪一项。
  TiebaApiException _sessionBroken(TiebaApiException cause) {
    final acc = store.currentAccount;
    lastWriteDiagnostic = _diagnose(cause);
    if (acc == null || acc.bduss.isEmpty) {
      return const TiebaApiException(-1, '账号登录信息已丢失，请重新登录。');
    }
    final missing = acc.writeBlockReason;
    if (missing.isNotEmpty) {
      return TiebaApiException(
        -1,
        '当前账号缺少 $missing，只能浏览、不能发言。'
        '请用「网页登录」重新登录，或粘贴含 STOKEN 的完整 Cookie。',
      );
    }
    return const TiebaSessionRejectedException(
      1,
      '登录态已失效（BDUSS / STOKEN / tbs 都在，服务端仍判未登录），'
      '需要清空旧 Cookie 重新登录。',
    );
  }

  /// 只记录字段是否存在，不写任何凭据内容。
  String _diagnose(TiebaApiException cause) {
    final acc = store.currentAccount;
    String has(String? v) => (v != null && v.isNotEmpty) ? '有' : '无';
    final fields = <String>[
      'BDUSS=${has(acc?.bduss)}',
      'STOKEN=${has(acc?.stoken)}',
      'tbs=${has(acc?.tbs)}',
      'z_id=${has(acc?.zid)}',
      'uid=${has(acc?.uid)}',
      'clientId=${has(api.device.clientId)}',
      'BAIDUID=${has(api.device.baiduId)}',
    ].join(' ');
    final stamp = DateTime.now().toIso8601String().substring(11, 19);
    return '$stamp code=${cause.code} msg=${cause.message}\n'
        '$fields\nsession=$sessionCheck';
  }

  /// 写操作前的登录态自检：补齐 STOKEN / z_id，缺 tbs 时重新取一次。
  ///
  /// 只粘贴 BDUSS、或网页登录时 Cookie 抓得太早，都会得到一个「能看不能写」的
  /// 半套会话——浏览接口只认 BDUSS，所以帖子照常能看，而任何写操作都会被服务端
  /// 回成 `用户未登录或登录失败`。这里尽量把缺的字段从 WebView 的 Cookie 罐补齐，
  /// 补不齐时抛一条能照着做的错误，而不是让服务端那句话直接甩给用户。
  ///
  /// STOKEN 一律以**贴吧域名**下那一份为准：passport / wappass 也种了同名 Cookie，
  /// 用错版本同样只会在写操作上失败（TiebaLite 的登录只读贴吧域名的 Cookie）。
  Future<void> ensureWritableSession() async {
    final acc = store.currentAccount;
    if (acc == null || acc.bduss.isEmpty) {
      throw const TiebaApiException(-1, '请先登录百度贴吧账号');
    }
    if (acc.canWrite && acc.zid.isNotEmpty) return;

    var next = acc;
    final jar = await NativeChannels.readTiebaCookies();
    // 罐里是别的账号时不要拿它的 STOKEN 覆盖当前账号。
    final jarBduss = jar['BDUSS'] ?? '';
    final trustJar = jarBduss.isEmpty || jarBduss == next.bduss;
    if (trustJar) {
      final stoken = jar['STOKEN'] ?? '';
      if (stoken.isNotEmpty && stoken != next.stoken) {
        next = next.copyWith(stoken: stoken);
      }
      final zid = jar['BAIDUZID'] ?? jar['ZID'] ?? '';
      if (zid.isNotEmpty && zid != next.zid) {
        next = next.copyWith(zid: zid);
      }
      final baiduId = jar['BAIDUID'] ?? '';
      if (next.baiduId.isEmpty && baiduId.isNotEmpty) {
        next = next.copyWith(baiduId: baiduId);
      }
    }
    if (next.tbs.isEmpty) {
      try {
        final info = await api.verifyLogin(
          bduss: next.bduss,
          stoken: next.stoken,
        );
        if (info.tbs.isNotEmpty) next = next.copyWith(tbs: info.tbs);
        if (info.nameShow.isNotEmpty) {
          next = next.copyWith(nameShow: info.nameShow);
        }
      } on Object {
        // 取不到 tbs 就先不拦，让真正发写请求时的服务端返回说了算。
      }
    }
    if (_accountChanged(acc, next)) {
      await store.saveAccount(next);
    }
    if (next.stoken.isEmpty && next.tbs.isEmpty) {
      throw TiebaApiException(
        -1,
        '当前账号只有 BDUSS（缺 ${next.writeBlockReason}），只能浏览、不能发言。'
        '请用「网页登录」重新登录，或粘贴含 STOKEN 的完整 Cookie。',
      );
    }
  }

  /// 写失败后的自愈：重读贴吧域名的 Cookie，用新的 STOKEN / z_id 换一次 tbs。
  ///
  /// 有变化才算成功（调用方据此决定要不要重试），没有变化说明这份会话确实死了。
  Future<bool> _refreshSession() async {
    final acc = store.currentAccount;
    if (acc == null || acc.bduss.isEmpty) return false;
    var next = acc;
    var changed = false;

    final jar = await NativeChannels.readTiebaCookies();
    final jarBduss = jar['BDUSS'] ?? '';
    if (jarBduss.isEmpty || jarBduss == next.bduss) {
      final stoken = jar['STOKEN'] ?? '';
      if (stoken.isNotEmpty && stoken != next.stoken) {
        next = next.copyWith(stoken: stoken);
        changed = true;
      }
      final zid = jar['BAIDUZID'] ?? jar['ZID'] ?? '';
      if (zid.isNotEmpty && zid != next.zid) {
        next = next.copyWith(zid: zid);
        changed = true;
      }
    }
    try {
      final info = await api.verifyLogin(bduss: next.bduss, stoken: next.stoken);
      sessionCheck = '通过';
      if (info.tbs.isNotEmpty && info.tbs != next.tbs) {
        next = next.copyWith(tbs: info.tbs);
        changed = true;
      }
    } on TiebaApiException catch (e) {
      sessionCheck = '失败(${e.code} ${e.message})';
    } on Object {
      sessionCheck = '异常';
    }
    if (!changed) return false;
    await store.saveAccount(next);
    return true;
  }

  bool _accountChanged(AccountRecord a, AccountRecord b) =>
      a.stoken != b.stoken ||
      a.tbs != b.tbs ||
      a.zid != b.zid ||
      a.baiduId != b.baiduId ||
      a.nameShow != b.nameShow;

  /// 帖子页 / 吧首页下发的 anti tbs 是当前会话的权威值，账号里的 tbs
  /// 缺失或过期时静默落库自愈（未登录时跳过，不触发全树重建）。
  Future<void> _absorbTbs(String tbs) async {
    if (tbs.isEmpty) return;
    await store.updateActiveTbsSilently(tbs);
  }

  Future<void> opAgree({
    required int threadId,
    int postId = 0,
    required bool agree,
    int objType = 3,
    int agreeType = 2,
  }) => _write(
    (_) => api.opAgree(
      threadId: threadId,
      postId: postId,
      opType: agree ? 0 : 1,
      objType: objType,
      agreeType: agreeType,
    ),
  );

  Future<List<ThreadStoreItem>> getThreadStore({
    int pageSize = 20,
    int offset = 0,
  }) => api.threadStore(pageSize: pageSize, offset: offset);

  Future<void> toggleThreadStore({
    required int threadId,
    int postId = 0,
    int? forumId,
    required bool collect,
  }) => _write(
    (tbs) => collect
        ? api.addThreadStore(
            threadId: threadId,
            postId: postId,
            tbsOverride: tbs,
          )
        : api.removeThreadStore(threadId: threadId, forumId: forumId),
  );

  Future<void> reply({
    required int forumId,
    required String forumName,
    required int threadId,
    required String content,
    int? quotePostId,
    int? subPostId,
    int? replyUid,
    String? tbsOverride,
    String vcode = '',
    String vcodeMd5 = '',
    String vcodeType = '',
  }) => _write(
    (tbs) => api.addPost(
      forumId: forumId,
      forumName: forumName,
      threadId: threadId,
      content: content,
      nameShow: store.currentAccount?.displayName ?? '',
      quotePostId: quotePostId,
      subPostId: subPostId,
      replyUid: replyUid,
      tbsOverride: tbs,
      vcode: vcode,
      vcodeMd5: vcodeMd5,
      vcodeType: vcodeType,
    ),
    tbsOverride: tbsOverride,
    refreshTbsFirst: true,
  );

  Future<void> createThread({
    required int forumId,
    required String forumName,
    required String title,
    required String content,
    String? tbsOverride,
    String vcode = '',
    String vcodeMd5 = '',
    String vcodeType = '',
  }) => _write(
    (tbs) => api.addThread(
      forumId: forumId,
      forumName: forumName,
      title: title,
      content: content,
      nameShow: store.currentAccount?.displayName ?? '',
      tbsOverride: tbs,
      vcode: vcode,
      vcodeMd5: vcodeMd5,
      vcodeType: vcodeType,
    ),
    tbsOverride: tbsOverride,
    refreshTbsFirst: true,
  );

  Future<UploadPicResult> uploadImage({
    required File file,
    required String forumName,
    int width = 1080,
    int height = 1080,
    bool? saveOrigin,
    int? waterType,
    void Function(double progress)? onProgress,
  }) async {
    final effectiveOrigin = saveOrigin ?? settings.loadOriginImage;
    final effectiveWater = waterType ?? settings.picWatermarkType;
    final prepared = await NativeChannels.compressImageForUpload(
      file,
      width: width,
      height: height,
      saveOrigin: effectiveOrigin,
    );
    final isTemp = prepared.path != file.path;
    final uploadFile = isTemp ? File(prepared.path) : file;
    try {
      return await _write(
        (_) => api.uploadPicture(
          file: uploadFile,
          forumName: forumName,
          width: prepared.width,
          height: prepared.height,
          saveOrigin: effectiveOrigin,
          waterType: effectiveWater,
          onProgress: onProgress,
        ),
      );
    } finally {
      if (isTemp) {
        try {
          if (uploadFile.existsSync()) await uploadFile.delete();
        } on Object {
          // 忽略临时压缩文件清理失败
        }
      }
    }
  }

  Future<void> votePoll({
    required int forumId,
    required int threadId,
    required List<int> optionIds,
  }) => _write(
    (_) => api.votePoll(
      forumId: forumId,
      threadId: threadId,
      optionIds: optionIds,
    ),
  );

  Future<void> deletePost({
    required int forumId,
    required String forumName,
    required int threadId,
    required int postId,
    bool isFloor = false,
    bool mine = true,
    String? tbsOverride,
  }) => _write(
    (tbs) => api.deletePost(
      forumId: forumId,
      forumName: forumName,
      threadId: threadId,
      postId: postId,
      isFloor: isFloor,
      mine: mine,
      tbsOverride: tbs,
    ),
    tbsOverride: tbsOverride,
  );

  Future<void> deleteThread({
    required int forumId,
    required String forumName,
    required int threadId,
    bool mine = true,
    bool hide = false,
    String? tbsOverride,
  }) => _write(
    (tbs) => api.deleteThread(
      forumId: forumId,
      forumName: forumName,
      threadId: threadId,
      mine: mine,
      hide: hide,
      tbsOverride: tbs,
    ),
    tbsOverride: tbsOverride,
  );

  Future<void> commitPrison({
    required int forumId,
    required String forumName,
    required int days,
    required String reason,
    int threadId = 0,
    int postId = 0,
    int userId = 0,
    String userName = '',
    String portrait = '',
    String? tbsOverride,
  }) => _write(
    (tbs) => api.commitPrison(
      forumId: forumId,
      forumName: forumName,
      days: days,
      reason: reason,
      threadId: threadId,
      postId: postId,
      userId: userId,
      userName: userName,
      portrait: portrait,
      tbsOverride: tbs,
    ),
    tbsOverride: tbsOverride,
  );

  Future<void> commitGood({
    required int forumId,
    required String forumName,
    required int threadId,
    required bool isGood,
    int classifyId = 0,
    String? tbsOverride,
  }) => _write(
    (tbs) => api.commitGood(
      forumId: forumId,
      forumName: forumName,
      threadId: threadId,
      isGood: isGood,
      classifyId: classifyId,
      tbsOverride: tbs,
    ),
    tbsOverride: tbsOverride,
  );

  Future<void> commitTop({
    required int forumId,
    required String forumName,
    required int threadId,
    required bool isTop,
    String? tbsOverride,
  }) => _write(
    (tbs) => api.commitTop(
      forumId: forumId,
      forumName: forumName,
      threadId: threadId,
      isTop: isTop,
      tbsOverride: tbs,
    ),
    tbsOverride: tbsOverride,
  );

  Future<String> reportUrl({required int postId}) =>
      api.reportUrl(postId: postId);

  // ---- User & Social ----

  Future<UserProfileResult> getUserProfile({
    int? targetUid,
    String targetPortrait = '',
    int page = 1,
  }) => api.userProfile(
    targetUid: targetUid,
    targetPortrait: targetPortrait,
    page: page,
  );

  Future<UserPostPageResult> getUserPostsPage({
    required int uid,
    int page = 1,
    bool isThread = true,
  }) => api.userPostsPage(uid: uid, page: page, isThread: isThread);

  Future<List<UserPostItem>> getUserPosts({
    required int uid,
    int page = 1,
    bool isThread = true,
  }) => api.userPosts(uid: uid, page: page, isThread: isThread);

  Future<({List<FollowedForum> items, bool hasMore})> getUserLikeForums({
    required int uid,
    int page = 1,
  }) => api.userLikeForums(uid: uid, page: page);

  Future<({List<TiebaUser> items, bool hasMore})> getFollowList({
    int? uid,
    int page = 1,
    bool isFans = false,
  }) => isFans
      ? api.fansList(uid: uid, page: page)
      : api.followList(uid: uid, page: page);

  Future<void> toggleFollowUser({
    required String portrait,
    required bool follow,
    String? tbsOverride,
  }) => _write(
    (tbs) => api.toggleFollowUser(
      portrait: portrait,
      follow: follow,
      tbsOverride: tbs,
    ),
    tbsOverride: tbsOverride,
  );

  /// 禁止或恢复某用户向自己发私信（调用官方 `setUserBlack` cmd=309697）。
  Future<void> setUserChatBlocked({
    required int targetUid,
    required bool blocked,
  }) => _write(
    (_) => api.setUserBlack(
      targetUid: targetUid,
      blockChat: blocked,
    ),
  );

  Future<void> modifyProfile({
    required String nickName,
    required String intro,
    required int sex,
  }) => _write(
    (_) => api.modifyProfile(nickName: nickName, intro: intro, sex: sex),
  );

  /// 上传新头像，返回服务端回的新头像路径（可能为空串，调用方再拉一次资料确认）。
  Future<String> uploadPortrait({required File file}) =>
      _write((_) => api.uploadPortrait(file: file));

  /// 头像改完后把新路径写回当前账号：底栏与「我的」页在资料还没刷新时
  /// 用的就是这份缓存，不写回会先显示旧头像。
  ///
  /// [force] 为 true 时即使路径没变也写一次：贴吧上传头像常常复用同一个
  /// portrait 地址只换内容，这时路径相等不代表头像没换，写一次能让订阅方
  /// 重新取一次图。
  Future<void> syncAccountPortrait(String portrait, {bool force = false}) async {
    final acc = store.currentAccount;
    if (acc == null || portrait.isEmpty) return;
    if (!force && acc.portrait == portrait) return;
    await store.saveAccount(acc.copyWith(portrait: portrait), activate: false);
  }

  // ---- Notifications ----

  Future<({List<NotificationItem> items, bool hasMore})> getReplyMe({
    int page = 1,
  }) => api.replyMe(page: page);

  Future<({List<NotificationItem> items, bool hasMore})> getAtMe({
    int page = 1,
  }) => api.atMe(page: page);

  /// 谁赞了我（`/c/u/feed/agreeme`）。
  Future<({List<NotificationItem> items, bool hasMore})> getAgreeMe({
    int page = 1,
  }) => api.agreeMe(page: page);

  /// 点赞通知缺头像/昵称时，按 uid 单独补一次资料。
  ///
  /// `agreeme` 实测不保证带操作人信息（字段形状随版本变），而用户资料接口
  /// `/c/u/user/profile` 只要给 uid 就能回昵称与 portrait，所以头像与名字
  /// 永远有第二条路可走。查不到就返回 null，界面保持「贴吧用户」。
  Future<TiebaUser?> getUserBrief(int uid) async {
    if (uid <= 0) return null;
    final cached = _userBriefCache[uid];
    if (cached != null) return cached;
    try {
      final res = await api.userProfile(targetUid: uid);
      final user = res.user;
      if (user.id <= 0 && user.nameShow.isEmpty && user.portrait.isEmpty) {
        return null;
      }
      _userBriefCache[uid] = user;
      return user;
    } on Object {
      // 补资料失败不该让通知列表报错，静默退化成占位。
      return null;
    }
  }

  /// uid → 资料。点赞通知会反复渲染同一批人，缓一层免得重复请求。
  final Map<int, TiebaUser> _userBriefCache = {};

  /// 已知资料的 uid 直接登记进来（来自磁盘缓存或上一次补全），后续不再请求。
  void primeUserBrief(int uid, {required String name, required String portrait}) {
    if (uid <= 0) return;
    final cached = _userBriefCache[uid];
    if (cached != null) {
      if (cached.nameShow.isNotEmpty || cached.portrait.isNotEmpty) return;
    }
    _userBriefCache[uid] = TiebaUser(
      id: uid,
      nameShow: name,
      portrait: portrait,
    );
  }

  /// 当前已补齐的 uid → 资料，供界面写回磁盘缓存。
  Map<int, TiebaUser> get userBriefCache => _userBriefCache;

  // ---- Search ----

  Future<SearchSugResult> getSearchSuggestions(String keyword) =>
      api.searchSuggestions(keyword);

  Future<({SearchForumItem? exact, List<SearchForumItem> fuzzy})> searchForum(
    String keyword,
  ) => api.searchForum(keyword);

  Future<({List<SearchThreadItem> items, bool hasMore})> searchThread({
    required String keyword,
    int page = 1,
    int order = 2,
    int filter = 1,
    String? forumName,
  }) => api.searchThread(
    keyword: keyword,
    page: page,
    order: order,
    filter: filter,
    forumName: forumName,
  );

  Future<List<SearchUserItem>> searchUser(String keyword) =>
      api.searchUser(keyword);

  // ---- Auth ----

  /// 使用抓取或手动粘贴的 Cookie（至少含 BDUSS）完成校验并落盘账号。
  ///
  /// 手动粘贴往往只带 BDUSS，而贴吧的写接口（回帖 / 收藏 / 点赞…）还要 STOKEN、
  /// tbs 与 z_id，缺一项就会得到「能看不能写」的半套会话。这里先用**贴吧域名**
  /// 下的 Cookie 把缺的字段补齐（与 TiebaLite 一致：它只读 tbwise 页面的 Cookie，
  /// 免得拿到 passport / wappass 那份对写接口无效的 STOKEN），再向 `/c/s/login`
  /// 换一次 tbs，尽量落一个完整会话。
  Future<AccountRecord> loginWithCookieString(String rawCookie) async {
    final vault = CookieVault()..loadFromRaw(rawCookie);
    final bduss = vault.bduss;
    if (bduss.isEmpty) {
      throw const TiebaApiException(-1, 'Cookie 中未找到 BDUSS');
    }
    final jar = await NativeChannels.readTiebaCookies();
    final jarBduss = jar['BDUSS'] ?? '';
    if (jarBduss.isEmpty || jarBduss == bduss) {
      vault.fillMissing(jar);
    } else {
      // 罐里是另一个账号的会话，只借与账号无关的字段。
      final baiduId = jar['BAIDUID'] ?? '';
      if (baiduId.isNotEmpty) vault.fillMissing({'BAIDUID': baiduId});
    }
    final stoken = vault.stoken;
    final info = await api.verifyLogin(bduss: bduss, stoken: stoken);
    if (info.uid.isEmpty) {
      throw const TiebaApiException(-1, 'BDUSS 校验失败，请重新登录');
    }
    final record = AccountRecord(
      uid: info.uid,
      name: info.name,
      nameShow: info.nameShow,
      portrait: info.portrait,
      bduss: bduss,
      stoken: stoken,
      tbs: info.tbs,
      cookie: vault.rawHeader,
      zid: vault.zid,
      baiduId: vault.baiduId,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await store.saveAccount(record, activate: true);
    if (vault.baiduId.isNotEmpty) {
      await api.device.updateBaiduId(vault.baiduId);
    }
    return record;
  }
}
