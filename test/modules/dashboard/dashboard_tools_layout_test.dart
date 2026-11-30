import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:moviepilot_mobile/applog/app_log.dart';
import 'package:moviepilot_mobile/modules/dashboard/controllers/dashboard_controller.dart';
import 'package:moviepilot_mobile/modules/dashboard/controllers/dashboard_tools.dart';
import 'package:moviepilot_mobile/modules/dashboard/models/dashboard_order_model.dart';
import 'package:moviepilot_mobile/modules/dashboard/pages/dashboard_page.dart';
import 'package:moviepilot_mobile/modules/mediaserver/controllers/mediaserver_controller.dart';
import 'package:moviepilot_mobile/modules/multifunction/controllers/multifunction_controller.dart';
import 'package:moviepilot_mobile/modules/multifunction/pages/multifunction_page.dart';
import 'package:moviepilot_mobile/services/api_client.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/services/server_api_version_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Api extends GetxService implements ApiClient {
  final paths = <String>[];
  @override
  String? get baseUrl => null;
  @override
  String get token => 'calendar-test';
  final payloads = <String, dynamic>{
    '/api/v1/download/clients': [
      {'name': '我的下载器', 'type': 'qbittorrent'},
    ],
    '/api/v1/dashboard/downloader': {'download_speed': 1024},
    '/api/v1/user/': [{}, {}],
    '/api/v1/plugin/sidebar_nav': [
      {'plugin_id': 'Example', 'title': '插件入口', 'nav_key': 'main'},
    ],
  };

  @override
  Future<Response<T>> get<T>(
    String path, {
    Map<String, dynamic>? queryParameters,
    String? token,
    int? timeout,
    Map<String, dynamic>? headers,
    bool skipUnauthorizedHandling = false,
    bool skipV3EnvelopeUnwrap = false,
  }) async {
    paths.add(path);
    return Response<T>(
      requestOptions: RequestOptions(path: path),
      statusCode: 200,
      data: (payloads[path] ?? <dynamic>[]) as T,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _App extends AppService {
  bool admin = true;
  String server = 'https://movies.example';
  @override
  bool get isSuperuser => admin;
  @override
  bool get canManage => admin;
  @override
  bool get canSubscribe => true;
  @override
  String get baseUrl => server;
}

class _Media extends GetxController implements MediaServerController {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _PreviewDashboard extends GetxController implements DashboardController {
  @override
  Future<void> onInit() async {
    super.onInit();
  }

  @override
  final displayedWidgets = ['下载器', '插件中心', '实用工具'].obs;
  @override
  final layoutReady = true.obs;
  @override
  final dashboardOrder = Rx<DashboardOrderModel?>(null);
  @override
  List<String> get orderedWidgetNames =>
      {...displayedWidgets, ...DashboardController.availableWidgets}.toList();
  @override
  late final tools = DashboardTools(
    Get.find<AppService>(),
    Get.find<ApiClient>(),
    Get.find<AppLog>(),
    (tool) => displayedWidgets.contains(tool.label),
  );
  @override
  void activateWidgets(Iterable<String> names) {
    for (final tool in DashboardTool.values) {
      if (names.contains(tool.label)) unawaited(tools.refresh(tool));
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
  @override
  Future<void> applyLocalDashboardLayout(
    List<String> visible, {
    List<String>? allInOrder,
  }) async {
    displayedWidgets.assignAll(visible);
    dashboardOrder.value = DashboardOrderModel(
      success: true,
      data: DashboardOrderData(
        value: [
          for (final name in allInOrder!)
            DashboardOrderItem(
              id: DashboardController.widgetIdByName[name]!,
              key: '',
            ),
        ],
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _App app;
  late _Api api;

  setUp(() {
    Get.testMode = true;
    SharedPreferences.setMockInitialValues({});
    app = Get.put<AppService>(_App()) as _App;
    api = Get.put<ApiClient>(_Api()) as _Api;
    Get.put<AppLog>(AppLog());
    Get.put<MediaServerController>(_Media());
  });
  tearDown(Get.reset);

  test('升级保留旧版顺序和开关，新卡片默认显示，再次启动恢复顺序和隐藏状态', () async {
    final dir = await Directory.systemTemp.createTemp('mplite-layout-');
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => dir.path);
    addTearDown(() async {
      messenger.setMockMethodCallHandler(channel, null);
      await dir.delete(recursive: true);
    });
    final file = File('${dir.path}/dashboard_config.json');
    final config = <String, bool>{
      for (final id in DashboardController.widgetIdByName.values) id: false,
    };
    for (final tool in DashboardTool.values) {
      config.remove(tool.id);
    }
    config['storage'] = true;
    config['quickActions'] = true;
    final profileKey = '${app.baseUrl}::0';
    await file.writeAsString(
      jsonEncode({
        'version': 1,
        'profiles': {
          profileKey: {
            'config': config,
            'order': [
              {'id': 'quickActions', 'key': ''},
              {'id': 'storage', 'key': ''},
            ],
          },
          '另一个账号': {'保留': true},
        },
      }),
    );
    var controller = DashboardController();
    await controller.onInit();
    expect(controller.displayedWidgets, [
      '快捷操作',
      '存储空间',
      '下载器',
      '插件中心',
      '实用工具',
    ]);
    expect(api.paths, isEmpty);
    final order = ['实用工具', '插件中心', '快捷操作', '下载器', '存储空间'];
    await controller.applyLocalDashboardLayout([
      '实用工具',
      '下载器',
    ], allInOrder: order);
    controller.activateWidgets(['插件中心']);
    expect(api.paths, isEmpty);
    controller.onClose();

    controller = DashboardController();
    await controller.onInit();
    addTearDown(controller.onClose);
    expect(controller.displayedWidgets, ['实用工具', '下载器']);
    expect(controller.orderedWidgetNames.take(order.length), order);
    expect(jsonDecode(await file.readAsString())['profiles']['另一个账号'], {
      '保留': true,
    });
    await controller.applyLocalDashboardLayout(
      [],
      allInOrder: controller.orderedWidgetNames,
    );
    expect(controller.displayedWidgets, isEmpty);
    final saving = controller.applyLocalDashboardLayout(['插件中心']);
    app.server = 'https://second.example';
    await saving;
    final profiles = jsonDecode(await file.readAsString())['profiles'] as Map;
    expect(profiles[profileKey]['config']['pluginCenter'], isTrue);
    expect(profiles.containsKey('${app.baseUrl}::0'), isFalse);
    expect(controller.displayedWidgets, isEmpty);
  });

  test('三个控件独立请求，普通账号只见获准入口，隐藏控件禁止刷新', () async {
    final shown = <DashboardTool>{};
    final tools = DashboardTools(app, api, Get.find<AppLog>(), shown.contains);
    for (final tool in DashboardTool.values) {
      await tools.refresh(tool, force: true);
    }
    expect(api.paths, isEmpty);
    shown.addAll(DashboardTool.values);
    await tools.refresh(DashboardTool.downloader);
    expect(api.paths, [
      '/api/v1/download/clients',
      '/api/v1/dashboard/downloader',
    ]);
    expect(tools.downloaderInfo.value.clients.single.name, '我的下载器');
    api.paths.clear();
    await Future.wait([
      tools.refresh(DashboardTool.plugins),
      tools.refresh(DashboardTool.plugins),
    ]);
    expect(api.paths, ['/api/v1/plugin/sidebar_nav']);
    expect(tools.sidebarNavItems.single.title, '插件入口');
    await tools.refresh(DashboardTool.utilities);
    expect(tools.userCount.value, 2);
    api.paths.clear();
    app.admin = false;
    expect(tools.canDisplay(DashboardTool.plugins), isFalse);
    expect(tools.utilities.map((item) => item.route), ['/workflow']);
    await tools.refresh(DashboardTool.plugins, force: true);
    await tools.refresh(DashboardTool.utilities, force: true);
    shown.remove(DashboardTool.downloader);
    await tools.refresh(DashboardTool.downloader, force: true);
    expect(api.paths, isEmpty);
  });

  testWidgets('主标签直接显示日程，右上数字打开各自订阅，管理入口按需加载', (tester) async {
    api.payloads['/api/v1/subscribe/'] = [
      {'type': '电视剧', 'name': '本季节目', 'tmdbid': 23, 'season': 1},
      {'type': '电影', 'name': '待定电影'},
      {'type': '音乐', 'name': '专辑'},
    ];
    api.payloads['/api/v1/tmdb/23/1'] = [
      {
        'air_date': '2026-11-30',
        'season_number': 1,
        'episode_number': 1,
        'name': '归途',
      },
    ];
    // 模拟平台资料损坏，已有的分集日程和主标签操作仍然可用。
    api.payloads['/api/v1/media/tmdb:23'] = [];
    Get.put(ServerApiVersionService(apiClient: api));
    Get.put(MultifunctionController(now: () => DateTime(2026, 11, 30)));
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final size in [const Size(360, 820), const Size(820, 1100)]) {
      tester.view.physicalSize = size;
      await tester.pumpWidget(
        GetMaterialApp(
          theme: size.width < 400 ? ThemeData.light() : ThemeData.dark(),
          home: const MultifunctionPage(),
          getPages: [
            GetPage(
              name: '/subscribe-movie',
              page: () => const Scaffold(body: Text('电影订阅列表')),
            ),
            GetPage(
              name: '/subscribe-tv',
              page: () => const Scaffold(body: Text('剧集订阅列表')),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('日历'), findsOneWidget);
      expect(find.text('本季节目'), findsOneWidget);
      expect(find.byTooltip('今天'), findsOneWidget);
      expect(find.byTooltip('返回'), findsNothing);
      expect(find.bySemanticsLabel('电影订阅，1'), findsOneWidget);
      expect(find.bySemanticsLabel('剧集订阅，1'), findsOneWidget);
      for (final oldTitle in [
        '上映日历',
        '订阅',
        '音乐订阅',
        '音乐库',
        '实用工具',
        '下载器',
        '插件中心',
      ]) {
        expect(find.text(oldTitle), findsNothing);
      }
      expect(tester.takeException(), isNull);
    }
    expect(api.paths.where((p) => p == '/api/v1/subscribe/'), hasLength(1));
    expect(api.paths, isNot(contains('/api/v1/site/')));
    for (final label in ['电影', '剧集']) {
      await tester.tap(find.bySemanticsLabel('$label订阅，1'));
      await tester.pumpAndSettle();
      expect(find.text('$label订阅列表'), findsOneWidget);
      Get.back<void>();
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byTooltip('日历选项'));
    await tester.pumpAndSettle();
    expect(find.text('站点管理'), findsOneWidget);
    expect(find.text('设置'), findsOneWidget);
    expect(api.paths, contains('/api/v1/site/'));
  });

  testWidgets('从首页编辑，拖动控件、隐藏插件后立即按顺序渲染', (tester) async {
    tester.view.physicalSize = const Size(440, 1050);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = Get.put<DashboardController>(_PreviewDashboard());
    await tester.pumpWidget(const GetMaterialApp(home: DashboardPage()));
    await tester.pumpAndSettle();
    expect(find.text('我的下载器'), findsOneWidget);
    expect(find.text('插件入口'), findsOneWidget);
    await tester.tap(find.byTooltip('编辑仪表盘'));
    await tester.pumpAndSettle();
    final utilityRow = find.byKey(const ValueKey('实用工具'));
    final handle = find.descendant(
      of: utilityRow,
      matching: find.byIcon(Icons.drag_handle),
    );
    final topRow = tester.getRect(find.byKey(const ValueKey('下载器')));
    final startDrag = tester.getCenter(handle);
    final gesture = await tester.startGesture(startDrag);
    await tester.pump();
    for (var y = startDrag.dy - 6; y >= topRow.top - 10; y -= 6) {
      await gesture.moveTo(Offset(startDrag.dx, y));
      await tester.pump(const Duration(milliseconds: 24));
    }
    await tester.pumpAndSettle();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(utilityRow).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('下载器'))).dy),
    );
    await tester.tap(
      find.descendant(
        of: find.byKey(const ValueKey('插件中心')),
        matching: find.byType(Switch),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('保存仪表盘'));
    await tester.pumpAndSettle();
    expect(controller.displayedWidgets, ['实用工具', '下载器']);
    expect(find.text('插件中心'), findsNothing);
    expect(
      tester.getTopLeft(find.text('实用工具')).dy,
      lessThan(tester.getTopLeft(find.text('下载器')).dy),
    );
    expect(tester.takeException(), isNull);
  });
}
