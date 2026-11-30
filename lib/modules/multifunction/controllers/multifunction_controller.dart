import 'dart:async';

import 'package:get/get.dart';
import 'package:moviepilot_mobile/applog/app_log.dart';
import 'package:moviepilot_mobile/modules/multifunction/debug/dashboard_calendar_debug_api.dart';
import 'package:moviepilot_mobile/modules/subscribe/controllers/subscribe_calendar_controller.dart';
import 'package:moviepilot_mobile/services/api_client.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/utils/image_util.dart';
import 'package:moviepilot_mobile/utils/toast_util.dart';

class SubscribePosterItem {
  const SubscribePosterItem({required this.poster, required this.route});

  final String poster;
  final String route;
}

class SubscribeDashboardInfo {
  const SubscribeDashboardInfo({
    this.movieCount = 0,
    this.tvCount = 0,
    this.posterItems = const [],
  });

  final int movieCount;
  final int tvCount;
  final List<SubscribePosterItem> posterItems;
}

class SiteDashboardInfo {
  const SiteDashboardInfo({
    this.siteCount = 0,
    this.totalUpload = 0,
    this.totalDownload = 0,
  });

  final int siteCount;
  final double totalUpload;
  final double totalDownload;
}

class MultifunctionController extends GetxController {
  MultifunctionController({
    DateTime Function()? now,
    bool debugCalendarMock = const bool.fromEnvironment('DEBUG_CALENDAR_MOCK'),
  }) : _now = now ?? DateTime.now,
       _debugCalendarMock = debugCalendarMock;

  final DateTime Function() _now;
  final bool _debugCalendarMock;
  final _appService = Get.find<AppService>();
  final _apiClient = Get.find<ApiClient>();
  final _log = Get.find<AppLog>();
  late final _calendarApi = DashboardCalendarDebugApi(
    client: _apiClient,
    now: _now,
    enabled: _debugCalendarMock,
  );

  final subscribeInfo = const SubscribeDashboardInfo().obs;
  final siteInfo = const SiteDashboardInfo().obs;
  final subscribeDataReady = false.obs;
  final siteDataReady = false.obs;
  int _subscriptionGeneration = 0;
  Future<void>? _loading;
  bool _requested = false;

  bool get canAccessSubscribe => _appService.canSubscribe;
  bool get canAccessManage => _appService.canManage;

  SubscribeCalendarController get calendar =>
      Get.isRegistered<SubscribeCalendarController>()
      ? Get.find<SubscribeCalendarController>()
      : Get.put(
          SubscribeCalendarController(
            loadOnReady: false,
            now: _now,
            debugCalendarMock: _debugCalendarMock,
          ),
        );

  @override
  void onReady() {
    super.onReady();
    if (!_requested) unawaited(refreshDashboard());
  }

  Future<void> refreshDashboard({bool force = false}) {
    _requested = true;
    return _loading ??=
        Future.wait([
          refreshSubscribeSection(force: force),
          _refreshSites(),
        ]).then<void>((_) {}).whenComplete(() {
          _loading = null;
        });
  }

  Future<void> _refreshSites() async {
    if (!canAccessManage) {
      siteInfo.value = const SiteDashboardInfo();
      siteDataReady.value = false;
      return;
    }
    try {
      if (await _loadSiteInfo()) siteDataReady.value = true;
    } catch (error, stack) {
      _log.handle(error, stackTrace: stack, message: '加载站点统计失败');
    }
  }

  Future<void> handleRouteTap(String route) async {
    if (!_appService.canAccessRoute(route)) {
      ToastUtil.info(_appService.accessDeniedMessage(route));
      return;
    }
    await Get.toNamed(route);
    if (isClosed) return;
    if (route == '/site') {
      await _refreshSites();
    } else {
      await refreshSubscribeSection();
    }
  }

  Future<void> refreshSubscribeSection({bool force = true}) async {
    final generation = ++_subscriptionGeneration;
    if (!canAccessSubscribe) {
      subscribeDataReady.value = false;
      subscribeInfo.value = const SubscribeDashboardInfo();
      if (Get.isRegistered<SubscribeCalendarController>()) {
        Get.find<SubscribeCalendarController>().reset();
      }
      return;
    }
    final target = calendar;
    final session = (_apiClient.baseUrl, _getToken());
    try {
      final rows = await _fetchSubscribeItems();
      if (!canAccessSubscribe ||
          generation != _subscriptionGeneration ||
          session != (_apiClient.baseUrl, _getToken()) ||
          isClosed) {
        return;
      }
      final media = rows
          .where(
            (row) =>
                _subscribeRouteForType(row['type']?.toString() ?? '') != null,
          )
          .toList();
      subscribeDataReady.value = true;
      _buildSubscribeInfo(media);
      if (!_calendarApi.enabled) {
        unawaited(_resolveMissingPosters(media, generation));
      }
      await target.loadFromSubscriptions(media, force: force);
    } catch (error, stack) {
      if (generation != _subscriptionGeneration || isClosed) return;
      _log.handle(error, stackTrace: stack, message: '订阅列表加载失败');
      subscribeDataReady.value = false;
      target.subscriptionLoadFailed();
    }
  }

  /// 订阅记录可展示的图片：海报缺失时退到背景图，二者都没有才算缺图。
  String _subscribeCoverOf(Map<String, dynamic> item) {
    final poster = (item['poster']?.toString() ?? '').trim();
    if (poster.isNotEmpty) return poster;
    return (item['backdrop']?.toString() ?? '').trim();
  }

  String? _subscribeRouteForType(String type) {
    final normalized = type.trim().toLowerCase();
    if (normalized.contains('movie') || normalized.contains('电影')) {
      return '/subscribe-movie';
    }
    if (normalized.contains('tv') ||
        normalized.contains('电视剧') ||
        normalized.contains('剧集')) {
      return '/subscribe-tv';
    }
    return null;
  }

  /// 按名称为没有封面的电影、剧集补图。
  Future<void> _resolveMissingPosters(
    List<Map<String, dynamic>> subscribes,
    int generation,
  ) async {
    // 每个分类各保留 3 个补齐名额。整体 take 会被某一类订阅占满，
    // 使另一类永远补不到封面、只能显示占位图。
    const perRouteLimit = 3;
    final missingByRoute = <String, List<Map<String, dynamic>>>{};
    for (final item in subscribes) {
      if (_subscribeCoverOf(item).isNotEmpty) continue;
      if ((item['name']?.toString() ?? '').trim().isEmpty) continue;
      final route = _subscribeRouteForType(item['type']?.toString() ?? '');
      if (route == null) continue;
      final bucket = missingByRoute.putIfAbsent(
        route,
        () => <Map<String, dynamic>>[],
      );
      if (bucket.length < perRouteLimit) bucket.add(item);
    }
    final missing = missingByRoute.values.expand((bucket) => bucket).toList();
    _log.debug(
      '[封面补齐] 总订阅 ${subscribes.length} 条，缺封面候选 ${missing.length} 条：'
      '${missing.map((e) => '${e['name']}(${e['type']})').join('、')}',
    );
    if (missing.isEmpty) return;
    final token = _getToken();
    if (token == null || token.isEmpty) {
      _log.warning('[封面补齐] 无有效登录态，跳过');
      return;
    }
    var changed = false;
    for (final item in missing) {
      final name = item['name'].toString().trim();
      final type = item['type']?.toString() ?? '';
      final route = _subscribeRouteForType(type);
      if (route == null || generation != _subscriptionGeneration || isClosed) {
        return;
      }
      try {
        final response = await _apiClient.get<dynamic>(
          '/api/v1/media/search',
          token: token,
          queryParameters: {
            'title': name,
            'type': 'media',
            // 多取几个候选：首个结果未必带封面，也未必是同一类媒体。
            'count': 4,
          },
        );
        final status = response.statusCode ?? 0;
        if (status >= 400) {
          _log.warning('[封面补齐] "$name" 搜索失败 HTTP $status');
          continue;
        }
        final data = response.data;
        final list = data is List
            ? data
            : data is Map && data['data'] is List
            ? data['data'] as List
            : null;
        if (list == null || list.isEmpty) {
          _log.debug('[封面补齐] "$name" 无搜索结果');
          continue;
        }
        final cover = _pickSearchCover(list, route: route, name: name);
        if (cover.isEmpty) {
          _log.debug(
            '[封面补齐] "$name" 命中 ${list.length} 条但均无封面字段，'
            '可用键: ${list.first is Map ? (list.first as Map).keys.toList() : list.first.runtimeType}',
          );
          continue;
        }
        item['poster'] = cover;
        changed = true;
        _log.debug(
          '[封面补齐] "$name" 已回填封面: '
          '${cover.length > 80 ? '${cover.substring(0, 80)}…' : cover}',
        );
      } catch (e, st) {
        _log.handle(e, stackTrace: st, message: '[封面补齐] "$name" 搜索异常');
      }
    }
    _log.debug('[封面补齐] 结束，${changed ? '有更新，重建订阅区' : '无变更'}');
    if (changed &&
        generation == _subscriptionGeneration &&
        !isClosed &&
        canAccessSubscribe) {
      _buildSubscribeInfo(subscribes);
    }
  }

  /// 从搜索结果中挑封面：优先同名且同分类，其次同分类，最后退到任意带封面的结果。
  String _pickSearchCover(
    List<dynamic> results, {
    required String route,
    required String name,
  }) {
    final normalizedName = name.trim().toLowerCase();
    String? routeCover;
    String? anyCover;
    for (final result in results) {
      if (result is! Map) continue;
      final cover = _coverFieldOf(result);
      if (cover.isEmpty) continue;
      anyCover ??= cover;
      final resultRoute = _subscribeRouteForType(
        (result['type'] ?? result['media_type'] ?? '').toString(),
      );
      if (resultRoute != route) continue;
      routeCover ??= cover;
      final title = (result['title'] ?? result['name'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
      if (title.isNotEmpty && title == normalizedName) return cover;
    }
    return routeCover ?? anyCover ?? '';
  }

  String _coverFieldOf(Map result) {
    for (final key in const [
      'poster',
      'poster_path',
      'cover_url',
      'backdrop_path',
    ]) {
      final value = (result[key]?.toString() ?? '').trim();
      if (value.isNotEmpty) return value;
    }
    return '';
  }

  String? _normalizeUsername(String? value) {
    final normalized = value?.trim();
    if (normalized == null || normalized.isEmpty) return null;
    return normalized.toLowerCase();
  }

  Set<String> _currentUsernames() {
    final current = {
      _normalizeUsername(_appService.loginResponse?.userName),
      _normalizeUsername(_appService.userInfo?.name),
    }.whereType<String>().toSet();
    if (current.isEmpty && !_appService.isSuperuser) {
      final stored = _normalizeUsername(
        _appService.currentStoredProfile?.username,
      );
      if (stored != null) current.add(stored);
    }
    return current;
  }

  bool _matchesCurrentUser(
    Map<String, dynamic> item,
    Set<String> currentUsernames,
  ) {
    if (_appService.isSuperuser) return true;
    if (currentUsernames.isEmpty) return false;
    final itemUsername = _normalizeUsername(item['username']?.toString());
    if (itemUsername == null) return false;
    return currentUsernames.contains(itemUsername);
  }

  String? _getToken() =>
      _appService.loginResponse?.accessToken ??
      _appService.latestLoginProfileAccessToken ??
      _apiClient.token;

  Future<List<Map<String, dynamic>>> _fetchSubscribeItems() async {
    final currentUsernames = _currentUsernames();
    final response = await _calendarApi.get(
      '/api/v1/subscribe/',
      token: _getToken(),
      username: currentUsernames.firstOrNull,
    );
    final status = response.statusCode ?? 0;
    if (status >= 400) {
      throw Exception('subscribe request failed');
    }
    final raw = response.data;
    if (raw is List) {
      return raw
          .whereType<Map<String, dynamic>>()
          .where((item) => _matchesCurrentUser(item, currentUsernames))
          .toList();
    }
    if (raw is Map<String, dynamic> && raw['data'] is List) {
      return (raw['data'] as List)
          .whereType<Map<String, dynamic>>()
          .where((item) => _matchesCurrentUser(item, currentUsernames))
          .toList();
    }
    throw const FormatException('订阅列表格式错误');
  }

  void _buildSubscribeInfo(List<Map<String, dynamic>> subscribes) {
    var movieCount = 0;
    var tvCount = 0;
    // 两种订阅各自保留一张背景和两张叠放的海报。
    const perRoutePosterLimit = 3;
    final posterItemsByRoute = <String, List<SubscribePosterItem>>{};
    for (final item in subscribes) {
      final type = (item['type']?.toString() ?? '').trim().toLowerCase();
      final route = _subscribeRouteForType(type);
      if (route == null) continue;
      if (route == '/subscribe-movie') {
        movieCount++;
      } else {
        tvCount++;
      }
      final cover = _subscribeCoverOf(item);
      if (cover.isEmpty) continue;
      final bucket = posterItemsByRoute.putIfAbsent(
        route,
        () => <SubscribePosterItem>[],
      );
      if (bucket.length >= perRoutePosterLimit) continue;
      bucket.add(SubscribePosterItem(poster: cover, route: route));
    }
    final posterItems = posterItemsByRoute.values
        .expand((bucket) => bucket)
        .toList();
    subscribeInfo.value = SubscribeDashboardInfo(
      movieCount: movieCount,
      tvCount: tvCount,
      posterItems: posterItems,
    );
  }

  Future<bool> _loadSiteInfo() async {
    if (!canAccessManage) {
      siteInfo.value = const SiteDashboardInfo();
      return false;
    }
    final siteResp = await _apiClient.get<dynamic>('/api/v1/site/');
    var count = 0;
    var siteOk = false;
    if ((siteResp.statusCode ?? 0) < 400) {
      final raw = siteResp.data;
      if (raw is List) {
        siteOk = true;
        count = raw.where((e) {
          if (e is! Map<String, dynamic>) return false;
          return _asInt(e['id']) != -1;
        }).length;
      }
    }

    final userDataResp = await _apiClient.get<dynamic>(
      '/api/v1/site/userdata/latest',
    );
    var totalUpload = 0.0;
    var totalDownload = 0.0;
    var userdataOk = false;
    if ((userDataResp.statusCode ?? 0) < 400) {
      final raw = userDataResp.data;
      if (raw is List) {
        userdataOk = true;
        for (final item in raw.whereType<Map<String, dynamic>>()) {
          totalUpload += _asDouble(item['upload']);
          totalDownload += _asDouble(item['download']);
        }
      }
    }
    siteInfo.value = SiteDashboardInfo(
      siteCount: count,
      totalUpload: totalUpload,
      totalDownload: totalDownload,
    );
    return siteOk || userdataOk;
  }

  String normalizePoster(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final url = ImageUtil.convertCacheImageUrl(raw);
    return url.isNotEmpty ? url : trimmed;
  }

  int _asInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  double _asDouble(dynamic value) {
    if (value is double) return value;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0;
    return 0;
  }
}
