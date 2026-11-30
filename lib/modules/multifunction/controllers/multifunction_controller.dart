import 'dart:async';

import 'package:get/get.dart';
import 'package:moviepilot_mobile/applog/app_log.dart';
import 'package:moviepilot_mobile/modules/multifunction/debug/dashboard_calendar_debug_api.dart';
import 'package:moviepilot_mobile/modules/subscribe/controllers/subscribe_calendar_controller.dart';
import 'package:moviepilot_mobile/modules/subscribe/models/subscribe_calendar_models.dart';
import 'package:moviepilot_mobile/services/api_client.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/utils/toast_util.dart';

class SubscribeDashboardInfo {
  const SubscribeDashboardInfo({this.movieCount = 0, this.tvCount = 0});

  final int movieCount;
  final int tvCount;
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
  bool canOpen(String route) => _appService.canAccessRoute(route);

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
    return _loading ??= refreshSubscribeSection(force: force).whenComplete(() {
      _loading = null;
    });
  }

  Future<void> refreshSites() async {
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
    if (route == '/subscribe-tv' || route == '/subscribe-movie') {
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
      var movies = 0;
      var series = 0;
      for (final row in rows) {
        switch (CalendarMediaKind.fromType(row['type'])) {
          case CalendarMediaKind.movie:
            movies++;
          case CalendarMediaKind.series:
            series++;
          case null:
            break;
        }
      }
      subscribeInfo.value = SubscribeDashboardInfo(
        movieCount: movies,
        tvCount: series,
      );
      subscribeDataReady.value = true;
      await target.loadFromSubscriptions(rows, force: force);
    } catch (error, stack) {
      if (generation != _subscriptionGeneration || isClosed) return;
      _log.handle(error, stackTrace: stack, message: '订阅列表加载失败');
      subscribeDataReady.value = false;
      target.subscriptionLoadFailed();
    }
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
