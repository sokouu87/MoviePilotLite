import 'package:altman_totp/services/totp_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moviepilot_mobile/modules/main_tab.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/applog/app_log.dart';
import 'package:moviepilot_mobile/modules/login/controllers/login_controller.dart';
import 'package:moviepilot_mobile/modules/login/models/login_profile.dart';
import 'package:moviepilot_mobile/modules/login/repositories/auth_repository.dart';
import 'package:moviepilot_mobile/modules/recommend/models/recommend_api_item.dart';
import 'package:moviepilot_mobile/modules/recommend/models/recommend_feed.dart';
import 'package:moviepilot_mobile/modules/recommend/services/recommend_feed_cache.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/utils/image_util.dart';
import 'package:moviepilot_mobile/utils/prefs_keys.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _server = 'https://moviepilot.test';

class _Totp extends GetxService implements TotpService {
  @override
  Future<void> load() async {}

  @override
  String? generateCurrentCode(String server, String username) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ImageConfig extends GetxService implements ImageUtil {
  _ImageConfig(this.offline);

  final bool offline;
  int loads = 0;

  @override
  Future<void> loadGlobalCachedConfig() async {
    loads++;
    if (offline) throw StateError('fixture offline');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends GetxService implements AuthRepository {
  _Auth(this.profile, this.app);

  final LoginProfile profile;
  final AppService app;
  final probes = <(String, String?)>[];
  bool online = false;

  @override
  Future<List<LoginProfile>> getProfilesAsync() async => [profile];

  @override
  Future<bool> probeServerConnectivity({
    required String server,
    String? accessToken,
  }) async {
    probes.add((server, accessToken));
    return online;
  }

  @override
  void restoreLocalSession({required LoginProfile profile}) {
    app.restoreSessionFromProfile(profile);
  }

  @override
  Future<List<String>> fetchWallpapers(String server) async => [
    'https://example.test/fallback.jpg',
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const scenarios = [
    (
      name: '同账号授权推荐缓存',
      tab: 1,
      allowed: true,
      cacheUser: 1,
      cacheServer: _server,
      cacheAge: 0,
      fast: true,
    ),
    (
      name: '缓存属于另一用户',
      tab: 1,
      allowed: true,
      cacheUser: 2,
      cacheServer: _server,
      cacheAge: 0,
      fast: false,
    ),
    (
      name: '缓存属于另一地址',
      tab: 1,
      allowed: true,
      cacheUser: 1,
      cacheServer: '$_server/other',
      cacheAge: 0,
      fast: false,
    ),
    (
      name: '发现权限关闭',
      tab: 1,
      allowed: false,
      cacheUser: 1,
      cacheServer: _server,
      cacheAge: 0,
      fast: false,
    ),
    (
      name: '上次停留在仪表盘',
      tab: 0,
      allowed: true,
      cacheUser: 1,
      cacheServer: _server,
      cacheAge: 0,
      fast: false,
    ),
    (
      name: '旧版探索编号继续传递给主导航且仍须探测网络',
      tab: 2,
      allowed: true,
      cacheUser: 1,
      cacheServer: _server,
      cacheAge: 0,
      fast: false,
    ),
    (
      name: '旧版更多编号恢复到第一位日历',
      tab: 3,
      allowed: true,
      cacheUser: 1,
      cacheServer: _server,
      cacheAge: 0,
      fast: false,
    ),
    (
      name: '榜单缓存已过期',
      tab: 1,
      allowed: true,
      cacheUser: 1,
      cacheServer: _server,
      cacheAge: 8,
      fast: false,
    ),
  ];
  for (final scenario in scenarios) {
    testWidgets(scenario.name, (tester) async {
      Get.testMode = true;
      SharedPreferences.setMockInitialValues({kIndexLastTabKey: scenario.tab});
      final app = Get.put(AppService());
      Get.put(AppLog());
      Get.put<TotpService>(_Totp());
      final image = _ImageConfig(scenario.fast);
      Get.put<ImageUtil>(image);
      final profile = LoginProfile(
        'id',
        _server,
        'fixture',
        'fixture',
        'fixture-token',
        'bearer',
        false,
        1,
        'fixture',
        1,
        '{"discovery":${scenario.allowed}}',
        false,
        DateTime.now(),
      );
      final auth = _Auth(profile, app);
      Get.put<AuthRepository>(auth);
      addTearDown(Get.reset);
      await RecommendFeedCache(
        server: scenario.cacheServer,
        userId: scenario.cacheUser,
      ).write(
        RecommendFeedSource.doubanMovies,
        (items: [RecommendApiItem(title: '缓存电影')], hasMore: true),
        now: DateTime.now().subtract(Duration(days: scenario.cacheAge)),
        isCurrent: () => true,
      );

      await tester.pumpWidget(
        GetMaterialApp(
          initialRoute: '/login',
          initialBinding: BindingsBuilder(
            () => Get.put<LoginController>(LoginController(), permanent: true),
          ),
          getPages: [
            GetPage(
              name: '/login',
              page: () => const Scaffold(body: Text('登录页')),
            ),
            GetPage(
              name: '/main',
              page: () => Scaffold(
                body: Text(
                  '启动标签 ${(Get.arguments['initialTab'] as MainTab).index}',
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      final login = Get.find<LoginController>();
      final expectedPosition = const [2, 3, 5, 0, 4][scenario.tab];
      if (scenario.fast) {
        expect(auth.probes, isEmpty);
        expect(app.hasRecommendSession, isTrue);
        expect(find.text('启动标签 $expectedPosition'), findsOneWidget);
        expect(image.loads, 1);
        expect(tester.takeException(), isNull);
      } else {
        expect(auth.probes, [(_server, 'fixture-token')]);
        expect(login.connectFailed.value, isTrue);
        expect(find.text('登录页'), findsOneWidget);
        expect(login.selectedProfile.value, profile);
        expect(login.serverController.text, _server);
        expect(image.loads, 0);

        auth.online = true;
        await login.retryBootstrap();
        await tester.pumpAndSettle();
        expect(auth.probes, hasLength(2));
        expect(login.connectFailed.value, isFalse);
        expect(find.text('启动标签 $expectedPosition'), findsOneWidget);
        expect(image.loads, 1);
      }
    });
  }

  test('主导航显示顺序与旧版设置双向兼容', () {
    expect(MainTab.navigationTabs.map((tab) => tab.label), [
      '日历',
      'AI',
      '仪表盘',
      '推荐',
      '搜索',
    ]);
    for (final (oldId, tab) in [
      (0, MainTab.dashboard),
      (1, MainTab.recommend),
      (2, MainTab.discover),
      (3, MainTab.calendar),
      (4, MainTab.search),
      (5, MainTab.ai),
    ]) {
      expect(MainTab.fromPreference(oldId), tab);
      expect(tab.preferenceId, oldId);
    }
    expect(MainTab.fromPreference(null), isNull);
    expect(List.generate(5, MainTab.fromLegacyIndex), [
      MainTab.dashboard,
      MainTab.discover,
      MainTab.recommend,
      MainTab.calendar,
      MainTab.search,
    ]);
  });
}
