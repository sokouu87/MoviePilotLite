import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:moviepilot_mobile/applog/app_log.dart';
import 'package:moviepilot_mobile/modules/login/models/login_response.dart';
import 'package:moviepilot_mobile/modules/profile/models/user_info.dart';
import 'package:moviepilot_mobile/modules/subscribe/controllers/subscribe_calendar_controller.dart';
import 'package:moviepilot_mobile/modules/subscribe/models/subscribe_calendar_models.dart';
import 'package:moviepilot_mobile/modules/subscribe/pages/subscribe_calendar_page.dart';
import 'package:moviepilot_mobile/modules/subscribe/widgets/release_calendar_card.dart';
import 'package:moviepilot_mobile/services/api_client.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/services/server_api_version_service.dart';

class _Api extends GetxService implements ApiClient {
  @override
  String baseUrl = 'https://calendar.invalid';
  @override
  String? get token => 'fixture';
  final data = <String, dynamic>{};
  final requests = <({String path, Map<String, dynamic>? query})>[];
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
    final key = Uri.parse(path).path;
    requests.add((path: key, query: queryParameters));
    final Object? payload = await data[key];
    return Response<T>(
      requestOptions: RequestOptions(path: path),
      statusCode: payload == null ? 404 : 200,
      data: payload as T?,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _App extends GetxService implements AppService {
  @override
  Future<void> onInit() async => super.onInit();
  @override
  bool canSubscribe = true;
  @override
  bool isSuperuser = true;
  String username = 'test';
  @override
  UserInfo? get userInfo => null;
  @override
  LoginResponse get loginResponse => LoginResponse(
    accessToken: 'fixture-$username',
    tokenType: 'Bearer',
    userId: 3,
    userName: username,
    level: 1,
    permissions: {'subscribe': canSubscribe},
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _tv(int id, {String? name}) => {
  'tmdbid': id,
  'type': '电视剧',
  'name': name ?? '订阅 $id',
  'username': 'test',
};
Map<String, dynamic> _ep(String date, int number, [String? title]) => {
  'air_date': date,
  'episode_number': number,
  'name': title ?? '第 $number 集',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Api api;
  late _App app;
  late SubscribeCalendarController calendar;
  late ServerApiVersionService version;
  setUp(() {
    api = Get.put<ApiClient>(_Api()) as _Api;
    app = Get.put<AppService>(_App()) as _App;
    Get.put<AppLog>(AppLog());
    version = Get.put(ServerApiVersionService(apiClient: api))
      ..markV3(api.baseUrl, false);
    calendar = Get.put(
      SubscribeCalendarController(
        loadOnReady: false,
        now: () => DateTime(2026, 11, 30),
      ),
    );
  });
  tearDown(Get.reset);

  test('电影上映日、跨来源单集、播映平台依实际服务端契约去重加载', () async {
    version.markV3(api.baseUrl, true);
    api.data['/api/v1/media/35'] = {
      'data': {'release_date': '2026-12-01', 'poster_path': '/poster.jpg'},
    };
    api.data['/api/v1/media/77'] = {
      'tmdb_id': 82,
      'networks': [
        {'name': 'ABC'},
      ],
    };
    api.data['/api/v1/tmdb/82/2'] = [_ep('2026-12-01', 3)];
    final rows = [
      {
        'name': '电影订阅',
        'type': '电影',
        'media_source': 'themoviedb',
        'media_id': '35',
        'date': '2024-07-10',
      },
      {
        'name': '电视剧订阅',
        'type': '剧集',
        'media_source': 'douban',
        'media_id': '77',
        'season': 2,
        'episode_group': 'group-1',
      },
    ];
    await calendar.loadFromSubscriptions(rows);
    await calendar.load(force: false);
    final days = groupCalendarReleases(calendar.allItems);
    expect(days.single.date, DateTime(2026, 12, 1));
    expect(days.single.shows.length, 2);
    final movie = calendar.allItems.singleWhere(
      (it) => it.subscription.kind == CalendarMediaKind.movie,
    );
    expect(movie.airTime, isEmpty);
    expect(movie.poster, '/poster.jpg');
    final tv = calendar.allItems.singleWhere(
      (it) => it.subscription.kind == CalendarMediaKind.series,
    );
    expect(tv.episodeLabel, 'S2E3 · 第 3 集');
    expect(tv.airTime, isEmpty);
    final presentation = await calendar.presentationFor(tv.subscription);
    expect(presentation['networks'], [
      {'name': 'ABC'},
    ]);
    expect(api.requests.firstWhere((r) => r.path.endsWith('/35')).query, {
      'type_name': '电影',
      'media_source': 'themoviedb',
    });
    expect(api.requests.where((r) => r.path.endsWith('/77')), hasLength(1));
    expect(api.requests.firstWhere((r) => r.path.endsWith('/2')).query, {
      'episode_group': 'group-1',
    });
    expect(api.requests.where((r) => r.path == '/api/v1/subscribe/'), isEmpty);
  });

  test('仅加载当前用户的订阅，切换用户丢弃旧的在途响应', () async {
    app.isSuperuser = false;
    final pending = Completer<List<dynamic>>();
    api.data['/api/v1/tmdb/1/1'] = pending.future;
    final old = calendar.loadFromSubscriptions([
      _tv(1),
      {..._tv(2), 'username': 'other'},
      {..._tv(3), 'username': null},
    ]);
    await Future<void>.delayed(Duration.zero);
    app.username = 'other';
    api.data['/api/v1/tmdb/2/1'] = [_ep('2026-12-02', 1)];
    await calendar.loadFromSubscriptions([
      _tv(1),
      {..._tv(2), 'username': 'other'},
    ]);
    pending.complete([_ep('2026-12-03', 1)]);
    await old;
    expect(calendar.allItems.single.subscription.title, '订阅 2');
    expect(api.requests.map((r) => r.path), [
      '/api/v1/tmdb/1/1',
      '/api/v1/tmdb/2/1',
    ]);
    app.canSubscribe = false;
    await calendar.load();
    expect(calendar.allItems, isEmpty);
    expect(api.requests, hasLength(2));
  });

  test('同名和相同 TMDB 数字的电影剧集不混组，重叠单集去重，缺失时刻不生成午夜', () async {
    final television = calendarSubscription(_tv(7, name: '同名'))!;
    final movie = calendarSubscription({..._tv(7, name: '同名'), 'type': '电影'})!;
    final groups = groupCalendarReleases([
      CalendarRelease(subscription: movie, day: DateTime(2026, 11, 30)),
      CalendarRelease.fromEpisode(television, {
        ..._ep('2026-11-30', 2),
        'id': 2,
      }),
      CalendarRelease.fromEpisode(television, {
        ..._ep('2026-11-30', 1),
        'id': 1,
        'air_time': '23:15:00',
      }),
      CalendarRelease.fromEpisode(television, {
        ..._ep('2026-11-30', 1),
        'id': 1,
      }),
      CalendarRelease.fromEpisode(television, _ep('2026-11-31', 9)),
    ]);
    expect(groups, hasLength(2));
    final series = groups.first.shows.singleWhere(
      (items) => items.first.subscription.kind == CalendarMediaKind.series,
    );
    expect(series.map((release) => release.episode), [1, 2]);
    expect(series.map((release) => release.airTime), ['23:15', '']);
    expect(groups.last.date, isNull);
    expect(releaseDayLabel(groups.first.date), '星期一, 2026年11月30日');
  });

  Future<void> mount(
    WidgetTester tester, {
    bool tab = false,
    ScrollController? scrollController,
    bool dark = false,
    double width = 440,
    int historyDays = 0,
    bool distinctHistory = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 640);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final rows = [
      for (var i = 1; i <= 5; i++) _tv(i),
      if (distinctHistory)
        for (var ago = 1; ago <= 24; ago++) _tv(500 + ago),
      {..._tv(100, name: '电影片名'), 'type': '电影'},
    ];
    if (distinctHistory) {
      for (var ago = 1; ago <= 24; ago++) {
        final id = 500 + ago;
        api.data['/api/v1/tmdb/$id/1'] = [
          _ep(
            DateTime(2026, 11, 30 - ago).toIso8601String().substring(0, 10),
            1,
          ),
        ];
        api.data['/api/v1/media/tmdb:$id'] = {
          'networks': [
            {'name': '测试台 $id'},
          ],
        };
      }
    }
    for (var i = 1; i <= 5; i++) {
      api.data['/api/v1/tmdb/$i/1'] = [
        for (var ago = historyDays; ago > 0; ago--)
          _ep(
            DateTime(2026, 11, 30 - ago).toIso8601String().substring(0, 10),
            100 - ago,
          ),
        if (i == 1) _ep('2026-11-11', 1),
        {..._ep('2026-11-30', 2), if (i == 1) 'air_time': '21:30:00'},
        if (i == 1) _ep('2026-11-30', 3),
        if (i == 1) _ep('2026-12-03', 4),
        if (i == 1) _ep('2027-02-01', 5),
        if (i == 1) _ep('2027-05-03', 6),
      ];
      api.data['/api/v1/media/tmdb:$i'] = {
        if (i == 1)
          'networks': [
            {'name': 'ABC'},
          ],
      };
    }
    api.data['/api/v1/media/tmdb:100'] = {'release_date': '2026-12-02'};
    await calendar.loadFromSubscriptions(rows);
    await tester.pumpWidget(
      GetMaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        home: tab
            ? SubscribeCalendarPage.tab(
                calendarController: calendar,
                scrollController: scrollController,
                subscriptionActions: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton(onPressed: () {}, child: const Text('18')),
                    TextButton(onPressed: () {}, child: const Text('61')),
                  ],
                ),
              )
            : const SubscribeCalendarPage(),
        getPages: [
          GetPage(
            name: '/media-detail',
            page: () => Scaffold(body: Text('详情 ${Get.parameters['path']}')),
          ),
          GetPage(
            name: '/subscribe-calendar',
            page: () => const SubscribeCalendarPage(),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder menuOption(String label) => find.descendant(
    of: find.byType(PopupMenuItem<VoidCallback>),
    matching: find.text(label),
  );

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byTooltip('显示选项'));
    await tester.pumpAndSettle();
  }

  Future<void> choose(
    WidgetTester tester,
    String label, {
    int index = 0,
  }) async {
    final option = menuOption(label).at(index);
    await tester.ensureVisible(option);
    await tester.tap(option);
    await tester.pumpAndSettle();
  }

  testWidgets('主标签的紧凑日程保留播出信息，多集底带和卡身都打开详情', (tester) async {
    await mount(tester, tab: true);
    await openMenu(tester);
    await choose(tester, '列表');
    expect(find.text('上映日历'), findsNothing);
    expect(find.byType(BackButton), findsNothing);
    expect(find.byType(ReleaseCalendarCard), findsWidgets);
    final menu = find.byTooltip('显示选项');
    expect(
      tester.getCenter(find.text('18')).dy,
      closeTo(tester.getCenter(menu).dy, 2),
    );
    expect(
      tester.getCenter(menu).dx,
      lessThan(tester.getCenter(find.text('18')).dx),
    );
    expect(
      tester.getCenter(find.text('18')).dx,
      lessThan(tester.getCenter(find.text('61')).dx),
    );
    expect(find.byTooltip('今天'), findsNothing);
    expect(find.byTooltip('筛选'), findsNothing);
    expect(find.byTooltip('日历选项'), findsNothing);
    expect(find.text('星期一, 2026年11月30日'), findsOneWidget);
    expect(find.text('S1E2 · 第 2 集'), findsWidgets);
    expect(find.text('21:30 · ABC'), findsOneWidget);
    expect(find.textContaining('00:00'), findsNothing);
    await tester.tap(find.text('+1 集'));
    await tester.pumpAndSettle();
    expect(find.text('详情 tmdb:1'), findsOneWidget);
    Get.back();
    await tester.pumpAndSettle();
    await tester.tap(find.text('订阅 1').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.text('详情 tmdb:1'), findsOneWidget);
    Get.back();
    await tester.pumpAndSettle();
    expect(find.text('日历'), findsOneWidget);
    final firstPoster = find.descendant(
      of: find.byType(ReleaseCalendarCard).first,
      matching: find.byType(AspectRatio),
    );
    expect(tester.getSize(firstPoster), const Size(48, 72));
    final group = find.ancestor(
      of: find.text('+1 集'),
      matching: find.byType(ReleaseCalendarCard),
    );
    expect(tester.getSize(group).height, lessThanOrEqualTo(92));
    expect(tester.getTopLeft(group).dx, 14);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏在同一个菜单切换剧集与电影、各日期范围及五种视图', (tester) async {
    await mount(tester, tab: true, dark: true, width: 390);
    expect(
      tester.getCenter(find.text('61')).dy,
      closeTo(tester.getCenter(find.byTooltip('显示选项')).dy, 2),
    );
    expect(find.text('星期一, 2027年2月1日'), findsNothing);
    await openMenu(tester);
    for (final heading in ['内容', '日期范围', '显示方式']) {
      expect(menuOption(heading), findsOneWidget);
    }
    expect(menuOption('回到今天'), findsNothing);
    await choose(tester, '90天');
    expect(find.text('星期一, 2027年2月1日', skipOffstage: false), findsOneWidget);
    expect(find.text('星期一, 2027年5月3日', skipOffstage: false), findsNothing);
    await openMenu(tester);
    await choose(tester, '全部', index: 1);
    expect(find.text('星期一, 2027年5月3日', skipOffstage: false), findsOneWidget);
    await openMenu(tester);
    await choose(tester, '30天');
    expect(find.text('星期一, 2027年2月1日', skipOffstage: false), findsNothing);
    for (final (label, columns) in [
      ('网格', 3),
      ('网格 x2', 2),
      ('网格 x3', 3),
      ('网格 x5', 5),
      ('列表', 1),
    ]) {
      await openMenu(tester);
      await choose(tester, label);
      expect(
        tester.getSize(find.byType(ReleaseCalendarCard).first).width,
        closeTo((390 - 28 - 6 * (columns - 1)) / columns, .1),
      );
    }
    await openMenu(tester);
    await choose(tester, '剧集');
    expect(find.text('电影片名'), findsNothing);
    await openMenu(tester);
    await choose(tester, '电影');
    expect(find.text('电影片名'), findsOneWidget);
    expect(find.text('订阅 1'), findsNothing);
    await openMenu(tester);
    await choose(tester, '全部');
    expect(find.text('订阅 1'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  for (final (width, columns) in [(390.0, 3), (640.0, 5), (820.0, 5)]) {
    testWidgets('日历标签默认 $width 宽显示 $columns 列', (tester) async {
      await mount(tester, tab: true, width: width);
      final card = find.byType(ReleaseCalendarCard).first;
      expect(tester.widget<ReleaseCalendarCard>(card).grid, isTrue);
      expect(
        tester.getSize(card).width,
        closeTo((width - 28 - 6 * (columns - 1)) / columns, .1),
      );
      await openMenu(tester);
      await choose(tester, '网格 x2');
      expect(tester.getSize(card).width, closeTo((width - 34) / 2, .1));
    });
  }

  testWidgets('320 点宽和大字号下显示按钮与两个计数同排，菜单可滚到最后一项', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await mount(tester, tab: true, width: 320);
    final menu = find.byTooltip('显示选项');
    for (final label in ['18', '61']) {
      expect(
        tester.getCenter(find.text(label)).dy,
        closeTo(tester.getCenter(menu).dy, 2),
      );
    }
    await openMenu(tester);
    await choose(tester, '网格 x5');
    expect(tester.takeException(), isNull);
  });

  testWidgets('超过一百条旧排期时首次打开和重按底栏均定位到今天，历史可回看且日期吸顶', (tester) async {
    final external = ScrollController();
    addTearDown(external.dispose);
    await mount(
      tester,
      tab: true,
      scrollController: external,
      historyDays: 24,
      distinctHistory: true,
    );
    final heading = find.text('星期一, 2026年11月30日');
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    final initial = tester.getTopLeft(heading).dy;
    expect(initial, inInclusiveRange(56, 110));
    expect(position.pixels, greaterThan(24 * 5 * 72));
    expect(
      api.requests.where((r) => r.path == '/api/v1/media/tmdb:512'),
      isEmpty,
    );
    final middle = tester.renderObject<RenderSliver>(
      find.byKey(
        ValueKey<DateTime?>(DateTime(2026, 11, 18)),
        skipOffstage: false,
      ),
    );
    position.jumpTo(middle.constraints.precedingScrollExtent + 2 * 72);
    await tester.pumpAndSettle();
    expect(
      api.requests.where((r) => r.path == '/api/v1/media/tmdb:512'),
      hasLength(1),
    );
    position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('星期五, 2026年11月6日')).dy,
      inInclusiveRange(56, 110),
    );
    SubscribeCalendarPage.returnToToday(external);
    await tester.pumpAndSettle();
    final after = tester.getTopLeft(heading).dy;
    expect(after, closeTo(initial, 1));
    position.jumpTo(position.pixels + 65);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(heading).dy, closeTo(after, 1));
    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(
      tester.getBottomRight(find.byType(ReleaseCalendarCard).last).dy,
      lessThanOrEqualTo(541),
    );
    SubscribeCalendarPage.returnToToday(external);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(heading).dy, closeTo(initial, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('主标签等待现成的订阅数据，并把错误重试交给同一来源；深链自行加载', (tester) async {
    var retries = 0;
    await tester.pumpWidget(
      GetMaterialApp(
        home: SubscribeCalendarPage.tab(
          calendarController: calendar,
          onRefresh: () async {
            retries++;
            await calendar.loadFromSubscriptions([]);
          },
        ),
        getPages: [
          GetPage(
            name: '/subscribe-calendar',
            page: () => const SubscribeCalendarPage(),
          ),
        ],
      ),
    );
    await tester.pump(const Duration(milliseconds: 70));
    expect(api.requests, isEmpty);
    calendar.subscriptionLoadFailed();
    await tester.pumpAndSettle();
    await tester.tap(find.text('订阅列表加载失败，请重试'));
    await tester.pumpAndSettle();
    expect(retries, 1);
    expect(api.requests, isEmpty);
    expect(find.text('当前范围内没有上映安排'), findsOneWidget);
    calendar.reset();
    api.data['/api/v1/subscribe/'] = [];
    Get.toNamed('/subscribe-calendar');
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    expect(api.requests.map((r) => r.path), ['/api/v1/subscribe/']);
    await openMenu(tester);
    await choose(tester, '回到今天');
    expect(find.text('当前范围内没有上映安排'), findsOneWidget);
  });
}
