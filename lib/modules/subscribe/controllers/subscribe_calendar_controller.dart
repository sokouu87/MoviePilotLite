import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:get/get.dart';
import 'package:moviepilot_mobile/applog/app_log.dart';
import 'package:moviepilot_mobile/modules/multifunction/debug/dashboard_calendar_debug_api.dart';
import 'package:moviepilot_mobile/modules/subscribe/models/subscribe_calendar_models.dart';
import 'package:moviepilot_mobile/services/api_client.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/services/ios_shared_session_service.dart';
import 'package:moviepilot_mobile/services/server_api_version_service.dart';

typedef _CalendarSession = ({
  String server,
  String token,
  bool administrator,
  String username,
  String profileName,
});

class SubscribeCalendarController extends GetxController {
  SubscribeCalendarController({
    this.loadOnReady = true,
    DateTime Function()? now,
    bool debugCalendarMock = const bool.fromEnvironment('DEBUG_CALENDAR_MOCK'),
  }) : _now = now ?? DateTime.now,
       _debugCalendarMock = debugCalendarMock;

  final bool loadOnReady;
  final DateTime Function() _now;
  final bool _debugCalendarMock;
  final _api = Get.find<ApiClient>();
  final _app = Get.find<AppService>();
  final _log = Get.find<AppLog>();
  late final _debugApi = DashboardCalendarDebugApi(
    client: _api,
    now: _now,
    enabled: _debugCalendarMock,
  );

  final allItems = <CalendarRelease>[].obs;
  final isLoading = false.obs;
  final hasLoaded = false.obs;
  final errorText = RxnString();

  _CalendarSession? _scope;
  DateTime? _loadedAt;
  String? _lastSignature;
  String? _pendingSignature;
  int _revision = 0;
  Future<void>? _pending;
  Map<String, List<CalendarRelease>> _bySeason = {};
  final _details = <String, Future<Map<String, dynamic>>>{};

  DateTime get today {
    final now = _now().toLocal();
    return DateTime(now.year, now.month, now.day);
  }

  _CalendarSession? get _currentSession {
    if (!_app.canSubscribe) return null;
    final login = _app.loginResponse;
    final token =
        login?.accessToken ?? _app.latestLoginProfileAccessToken ?? _api.token;
    if (token == null || token.trim().isEmpty) return null;
    final admin = _app.isSuperuser;
    final profileName = admin
        ? ''
        : (_app.userInfo?.name ?? '').trim().toLowerCase();
    var username = admin ? '' : (login?.userName ?? '').trim().toLowerCase();
    if (!admin && username.isEmpty && profileName.isEmpty) {
      username = (_app.currentStoredProfile?.username ?? '')
          .trim()
          .toLowerCase();
    }
    return (
      server: (_api.baseUrl ?? '').trim().replaceFirst(RegExp(r'/+$'), ''),
      token: token,
      administrator: admin,
      username: username,
      profileName: profileName,
    );
  }

  @override
  void onReady() {
    super.onReady();
    if (loadOnReady) unawaited(load(force: false));
  }

  void notifyWidgetOpened() {
    if (Get.isRegistered<IosSharedSessionService>()) {
      Get.find<IosSharedSessionService>().reloadWidgets();
    }
  }

  void reset() {
    _revision++;
    _pending = null;
    _scope = null;
    _pendingSignature = null;
    _lastSignature = null;
    _loadedAt = null;
    _bySeason = {};
    _details.clear();
    allItems.clear();
    isLoading.value = false;
    hasLoaded.value = false;
    errorText.value = null;
  }

  void subscriptionLoadFailed() {
    final session = _currentSession;
    if (session != _scope) reset();
    if (session != null) errorText.value = '订阅列表加载失败，请重试';
  }

  Future<void> load({bool force = true}) => _start(null, force);

  Future<void> loadFromSubscriptions(
    List<Map<String, dynamic>> rows, {
    bool force = false,
  }) => _start(rows, force);

  Map<String, CalendarSubscription> _jobs(
    List<Map<String, dynamic>> rows,
    _CalendarSession session,
  ) {
    final jobs = <String, CalendarSubscription>{};
    for (final raw in rows) {
      final owner = raw['username']?.toString().trim().toLowerCase() ?? '';
      if (!session.administrator &&
          (owner.isEmpty ||
              (owner != session.username && owner != session.profileName))) {
        continue;
      }
      final sub = calendarSubscription(raw);
      if (sub != null) jobs.putIfAbsent(sub.seasonKey, () => sub);
    }
    return jobs;
  }

  String _signature(Map<String, CalendarSubscription> jobs) => jsonEncode([
    for (final job in jobs.values)
      [job.seasonKey, job.title, job.poster, job.year, job.tmdbId],
  ]);

  Future<void> _start(List<Map<String, dynamic>>? rows, bool force) {
    final session = _currentSession;
    if (_scope != session) reset();
    if (session == null) {
      errorText.value = '需要登录并具有订阅权限';
      return Future.value();
    }
    _scope = session;
    final jobs = rows == null ? null : _jobs(rows, session);
    final signature = jobs == null ? null : _signature(jobs);
    if (_pending != null && (jobs == null || signature == _pendingSignature)) {
      return _pending!;
    }
    if (!force &&
        _loadedAt != null &&
        errorText.value == null &&
        (signature == null || signature == _lastSignature) &&
        _now().difference(_loadedAt!) < const Duration(minutes: 15)) {
      return Future.value();
    }
    final revision = ++_revision;
    _pendingSignature = signature;
    _details.clear();
    isLoading.value = true;
    errorText.value = null;
    final pending = _collect(session, revision, jobs).whenComplete(() {
      if (revision != _revision) return;
      if (_scope != _currentSession) {
        reset();
        return;
      }
      isLoading.value = false;
      _pending = null;
    });
    _pending = pending;
    return pending;
  }

  bool _isCurrent(_CalendarSession session, int revision) =>
      !isClosed && revision == _revision && session == _currentSession;

  Future<void> _collect(
    _CalendarSession session,
    int revision,
    Map<String, CalendarSubscription>? supplied,
  ) async {
    try {
      final jobs =
          supplied ??
          _jobs(_list(await _get(session, '/api/v1/subscribe/')), session);
      if (!_isCurrent(session, revision)) return;
      _pendingSignature = _signature(jobs);
      final result = {
        for (final key in jobs.keys)
          if (_bySeason.containsKey(key)) key: _bySeason[key]!,
      };
      final iterator = jobs.values.iterator;
      var failed = 0;
      Future<void> fetchNext() async {
        while (_isCurrent(session, revision) && iterator.moveNext()) {
          final sub = iterator.current;
          try {
            final items = await _releases(session, sub);
            result[sub.seasonKey] = items;
            if (allItems.isEmpty &&
                items.isNotEmpty &&
                _isCurrent(session, revision)) {
              allItems.assignAll(items);
            }
          } catch (e, stack) {
            failed++;
            _log.handle(e, stackTrace: stack, message: '上映日历加载失败 ${sub.title}');
          }
        }
      }

      await Future.wait(
        List.generate(math.min(jobs.length, 4), (_) => fetchNext()),
      );
      if (!_isCurrent(session, revision)) return;
      _bySeason = result;
      allItems.assignAll(result.values.expand((items) => items));
      if (failed > 0) {
        errorText.value = failed == jobs.length ? '日历加载失败，请重试' : '部分订阅加载失败，请重试';
      }
      if (jobs.isEmpty || failed < jobs.length) {
        hasLoaded.value = true;
        _lastSignature = _pendingSignature;
        _loadedAt = _now();
      }
    } catch (e, stack) {
      if (!_isCurrent(session, revision)) return;
      _log.handle(e, stackTrace: stack, message: '上映日历订阅列表加载失败');
      subscriptionLoadFailed();
    }
  }

  Future<List<CalendarRelease>> _releases(
    _CalendarSession session,
    CalendarSubscription sub,
  ) async {
    if (sub.kind == CalendarMediaKind.movie) {
      final detail = await _detailsFor(session, sub);
      return [
        CalendarRelease(
          subscription: sub,
          day: releaseDay(detail['release_date']),
          poster: sub.poster.isNotEmpty
              ? sub.poster
              : detail['poster_path']?.toString() ?? '',
        ),
      ];
    }
    var id = sub.tmdbId;
    if (id == null) {
      final detail = await _detailsFor(session, sub);
      id = int.tryParse('${detail['tmdb_id']}');
    }
    if (id == null || id <= 0) return [];
    final raw = await _get(
      session,
      '/api/v1/tmdb/$id/${sub.season}',
      query: {
        if (sub.episodeGroup.isNotEmpty) 'episode_group': sub.episodeGroup,
      },
    );
    return [for (final ep in _list(raw)) CalendarRelease.fromEpisode(sub, ep)];
  }

  /// 平台信息在媒体详情中，只有可见剧目的卡片才加载。同一剧的各季、各集共用请求。
  Future<Map<String, dynamic>> presentationFor(CalendarSubscription sub) async {
    final session = _currentSession;
    if (session == null || session != _scope) return {};
    try {
      return await _detailsFor(session, sub);
    } catch (_) {
      // 海报和播出平台是补充信息，获取失败仍显示已有的排期。
      return {};
    }
  }

  Future<Map<String, dynamic>> _detailsFor(
    _CalendarSession session,
    CalendarSubscription sub,
  ) {
    return _details.putIfAbsent(sub.mediaKey, () async {
      final v3 = await Get.find<ServerApiVersionService>().isV3();
      final id = Uri.encodeComponent(sub.identity.id);
      final path = v3 ? id : '${sub.identity.legacyKey.split(':').first}:$id';
      final raw = await _get(
        session,
        '/api/v1/media/$path',
        query: {
          'type_name': sub.kind.label,
          if (v3) 'media_source': sub.identity.source,
        },
      );
      if (raw is! Map<String, dynamic>) throw const FormatException('媒体详情格式错误');
      return raw;
    });
  }

  Future<dynamic> _get(
    _CalendarSession session,
    String path, {
    Map<String, dynamic>? query,
  }) async {
    if (session != _currentSession || isClosed) throw StateError('登录会话已变化');
    // 固定请求开始时的服务器和凭据，切换账号时忽略旧结果。
    final params = query == null || query.isEmpty ? null : query;
    final response = _debugApi.enabled
        ? await _debugApi.get(
            path,
            token: session.token,
            username: session.username.isEmpty
                ? session.profileName
                : session.username,
            queryParameters: params,
          )
        : await _api.get<dynamic>(
            '${session.server}$path',
            token: session.token,
            queryParameters: params,
            timeout: 22,
          );
    if (session != _currentSession || isClosed) throw StateError('登录会话已变化');
    final status = response.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw ApiHttpException(status, response.statusMessage);
    }
    final raw = response.data;
    if (raw is Map && raw['success'] == false) {
      throw const FormatException('日历数据请求失败');
    }
    return raw is Map && raw.containsKey('data') ? raw['data'] : raw;
  }

  List<Map<String, dynamic>> _list(dynamic raw) {
    if (raw is! List) throw const FormatException('日历数据不是列表');
    return raw.whereType<Map<String, dynamic>>().toList();
  }

  @override
  void onClose() {
    _revision++;
    super.onClose();
  }
}
