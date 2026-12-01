import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/modules/discover/controllers/discover_controller.dart';
import 'package:moviepilot_mobile/modules/discover/pages/discover_page.dart';
import 'package:moviepilot_mobile/modules/index.dart';
import 'package:moviepilot_mobile/modules/main_tab.dart';
import 'package:moviepilot_mobile/modules/multifunction/controllers/multifunction_controller.dart';
import 'package:moviepilot_mobile/modules/recommend/controllers/recommend_controller.dart';
import 'package:moviepilot_mobile/modules/recommend/models/recommend_api_item.dart';
import 'package:moviepilot_mobile/modules/recommend/models/recommend_feed.dart';
import 'package:moviepilot_mobile/modules/recommend/pages/recommend_page.dart';
import 'package:moviepilot_mobile/modules/recommend/widgets/recommend_item_card.dart';
import 'package:moviepilot_mobile/modules/subscribe/controllers/subscribe_service.dart';
import 'package:moviepilot_mobile/modules/subscribe/models/subscribe_models.dart';
import 'package:moviepilot_mobile/modules/subscribe/models/subscribe_lookup.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/services/media_library_status.dart';
import 'package:moviepilot_mobile/services/ios_widget_navigation_service.dart';
import 'package:moviepilot_mobile/theme/app_theme.dart';
import 'package:moviepilot_mobile/widgets/floating_glass_surface.dart';

class _FakeAppService extends GetxService implements AppService {
  @override
  Future<void> onInit() async => super.onInit();

  @override
  bool get canSearch => true;

  @override
  bool get canSubscribe => true;

  @override
  bool get hasLoggedInSession => false;
  @override
  bool hasRecommendSession = false;

  @override
  final backgroundImageBytes = Rxn<Uint8List>();
  @override
  final recommendSessionRevision = 0.obs;
  @override
  bool get canDiscovery => true;
  @override
  final hideBottomNavBar = false.obs;
  @override
  final backgroundImageEnabled = false.obs;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FixedDiscover extends GetxController implements DiscoverController {
  _FixedDiscover([this.items = const []]);
  final List<RecommendApiItem> items;
  @override
  final sourceEntries = <DiscoverSourceEntry>[].obs;

  @override
  void ensureUserCookieRefreshed() {}
  @override
  List<RecommendApiItem> currentItems() => items;
  @override
  bool isLoading() => false;
  @override
  String? errorText() => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FixedRecommendations extends GetxController
    implements RecommendController {
  _FixedRecommendations(this.feed);

  @override
  final RecommendFeed feed;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _RestrictedCalendar extends GetxController
    implements MultifunctionController {
  int refreshes = 0;

  @override
  bool get canAccessSubscribe => false;
  @override
  Future<void> refreshDashboard({bool force = false}) async {
    refreshes++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSubscribeService extends GetxService implements SubscribeService {
  final _status = <SubscribeLookup, Rxn<SubscribeItem>>{};
  final libraryAnswers = <String, bool>{};
  final subscribedKeys = <String>{};
  final toggles = <(String, bool)>[];
  @override
  late final posterLibrary = PosterLibraryStatus(
    (q) async => libraryAnswers[q.metadata.title] ?? false,
  );

  @override
  Rxn<SubscribeItem> subscribeStatusRx(SubscribeLookup key) =>
      _status.putIfAbsent(key, Rxn<SubscribeItem>.new);

  @override
  void prefetchSubscribeStatus(SubscribeLookup key) {
    if (subscribedKeys.contains(key.mediaKey)) {
      scheduleMicrotask(
        () => subscribeStatusRx(key).value = const SubscribeItem(id: 1),
      );
    }
  }

  @override
  Future<(bool, int?)> toggleMediaSubscribe({
    required String mediaKey,
    required bool isTv,
    required bool isSubscribed,
    String? doubanid,
    String? name,
    int? season,
    String? year,
    String? tmdbid,
    String? subscribeId,
  }) async {
    toggles.add((mediaKey, isSubscribed));
    return (true, 1);
  }

  @override
  void refreshChangedSubscription(SubscribeLookup changed) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CachedFirstPages implements RecommendFeedStorage {
  @override
  Future<Map<RecommendFeedSource, FeedSnapshot>> read(DateTime now) async => {
    for (final source in RecommendFeedTab.combined.sources)
      source: (
        page: (
          items: [for (var rank = 1; rank <= 3; rank++) _item(source, 1, rank)],
          hasMore: source == RecommendFeedSource.doubanMovies,
        ),
        isFresh: true,
      ),
  };

  @override
  Future<void> write(
    RecommendFeedSource source,
    FeedPage page, {
    required DateTime now,
    required bool Function() isCurrent,
  }) async {}
}

RecommendApiItem _item(RecommendFeedSource source, int page, int rank) =>
    RecommendApiItem(
      title: '${source.name} $page-$rank',
      year: '2026',
      type: source.isMovie ? '电影' : '电视剧',
      source: source.catalog,
      mediaid_prefix: source.catalog == 'douban' ? 'douban' : 'tmdb',
      media_id: '${source.index + 1}$page$rank',
      overview: '榜单作品简介',
    );

Future<FeedPage> _stablePage(RecommendFeedSource source, int page) async => (
  items: [for (var rank = 1; rank <= 12; rank++) _item(source, page, rank)],
  hasMore: false,
);

Future<void> _mount(
  WidgetTester tester, {
  FeedPageLoader loadPage = _stablePage,
  ScrollController? scrollController,
  double width = 390,
  double textScale = 1,
  double floatingBarInset = 0,
  TargetPlatform? platform,
  void Function(Map<String, String?>)? onDetail,
  Widget Function(Widget)? wrapHome,
  RecommendFeedStorage? storage,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 844);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final feed = RecommendFeed(
    loadPage: loadPage,
    now: () => DateTime(2026, 11),
    storageForSession: storage == null ? null : () => storage,
  );
  addTearDown(feed.dispose);
  final page = RecommendPage(
    feed: feed,
    scrollController: scrollController,
    floatingBarInset: floatingBarInset,
  );
  await tester.pumpWidget(
    GetMaterialApp(
      theme: AppTheme.lightTheme.copyWith(platform: platform),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: wrapHome?.call(page) ?? page,
      getPages: [
        GetPage(
          name: '/media-detail',
          page: () {
            onDetail?.call(Map.of(Get.parameters));
            return Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Get.back<void>(),
                  child: const Text('返回推荐'),
                ),
              ),
            );
          },
        ),
      ],
    ),
  );
  await tester.pumpAndSettle();
}

Finder get _cards => find.byType(RecommendItemCard);
Finder get _wall => find.byType(CustomScrollView);
Finder _category(String label) =>
    find.descendant(of: find.byType(TabBar), matching: find.text(label));

List<String?> _tabLabels(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(of: find.byType(Tab), matching: find.byType(Text)),
    )
    .map((label) => label.data)
    .toList();

void main() {
  setUp(() {
    Get.testMode = true;
    Get.put<AppService>(_FakeAppService());
    Get.put<SubscribeService>(_FakeSubscribeService());
  });

  tearDown(() {
    Get.reset();
    Get.testMode = false;
  });

  testWidgets('推荐与探索的真实海报在片名前同时显示入库和订阅', (tester) async {
    final app = Get.find<AppService>() as _FakeAppService;
    app.hasRecommendSession = true;
    final sub = Get.find<SubscribeService>() as _FakeSubscribeService;
    sub.libraryAnswers['双标识作品'] = true;
    sub.subscribedKeys.add('tmdb:12');
    const item = RecommendApiItem(
      title: '双标识作品',
      year: '2026',
      type: '电影',
      tmdb_id: '12',
    );
    await _mount(
      tester,
      loadPage: (source, page) async => (items: [item], hasMore: false),
    );
    void checkTitle() {
      final title = find.text('双标识作品').hitTestable().first;
      final tick = find.byIcon(Icons.check_circle_rounded).first;
      final heart = find.byIcon(Icons.favorite_rounded).first;
      expect(tester.getCenter(tick).dx, lessThan(tester.getCenter(heart).dx));
      expect(tester.getCenter(heart).dx, lessThan(tester.getTopLeft(title).dx));
      expect(
        tester.getCenter(tick).dy,
        closeTo(tester.getCenter(title).dy, 0.5),
      );
      expect(
        tester.getCenter(heart).dy,
        closeTo(tester.getCenter(title).dy, 0.5),
      );
      expect(
        tester
            .widget<Icon>(find.byIcon(Icons.check_circle_rounded).first)
            .color,
        const Color(0xFF81C784),
      );
    }

    checkTitle();
    Get.put<DiscoverController>(_FixedDiscover([item]));
    await tester.tap(find.byTooltip('探索'));
    await tester.pumpAndSettle();
    checkTitle();
    app.hasRecommendSession = false;
    app.recommendSessionRevision.value++;
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite_rounded), findsNothing);
    expect(find.byIcon(Icons.check_circle_rounded), findsNothing);
    expect(find.text('双标识作品').hitTestable(), findsOneWidget);
  });
  testWidgets('综合默认打开，五个同级标签按序显示，海报随宽度调整列数', (tester) async {
    await _mount(tester);

    expect(tester.widget<TabBar>(find.byType(TabBar)).controller?.index, 1);
    expect(find.byTooltip('探索').hitTestable(), findsOneWidget);
    expect(_tabLabels(tester), ['综合', '电影', '电视剧', '动漫', '国产']);
    expect(find.text('doubanMovies 1-1'), findsOneWidget);
    expect(find.text('doubanGlobal 1-1'), findsOneWidget);

    for (final (width, columns) in [
      (390.0, 2),
      (600.0, 3),
      (820.0, 4),
      (1024.0, 5),
    ]) {
      tester.view.physicalSize = Size(width, 844);
      await tester.pumpAndSettle();
      final rects = tester
          .widgetList<RecommendItemCard>(_cards)
          .map((card) => tester.getRect(find.byWidget(card)))
          .toList();
      final firstRow = rects.where((rect) => rect.top == rects.first.top);
      expect(
        firstRow.map((rect) => rect.left).toSet(),
        hasLength(columns),
        reason: '宽度 $width',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('推荐内最左探索支持点按与横滑，保留真实探索的筛选入口', (tester) async {
    Get.put<DiscoverController>(_FixedDiscover());
    await _mount(tester);

    final view = find.byType(TabBarView);
    await tester.tap(find.byTooltip('探索'));
    await tester.pumpAndSettle();
    expect(find.byType(DiscoverPage), findsOneWidget);
    expect(find.byTooltip('筛选').hitTestable(), findsOneWidget);
    expect(find.text('当前条件没有匹配作品').hitTestable(), findsOneWidget);

    await tester.drag(view, const Offset(-315, 0));
    await tester.pumpAndSettle();
    expect(find.text('tmdbMovies 1-1').hitTestable(), findsOneWidget);

    await tester.drag(view, const Offset(315, 0));
    await tester.pumpAndSettle();
    expect(find.byTooltip('筛选').hitTestable(), findsOneWidget);
  });

  testWidgets('旧探索路由打开推荐内最左页，切回综合仍能浏览榜单', (tester) async {
    final feed = RecommendFeed(loadPage: _stablePage, now: DateTime.now);
    addTearDown(feed.dispose);
    Get.put<IosWidgetNavigationService>(IosWidgetNavigationService());
    Get.put<RecommendController>(_FixedRecommendations(feed));
    Get.put<DiscoverController>(_FixedDiscover());
    await tester.pumpWidget(const GetMaterialApp(home: Index(initialIndex: 1)));
    await tester.pumpAndSettle();
    expect(find.byTooltip('筛选').hitTestable(), findsOneWidget);
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller?.index, 0);
    await tester.tap(_category('综合'));
    await tester.pumpAndSettle();
    expect(find.text('tmdbMovies 1-1').hitTestable(), findsOneWidget);
  });

  testWidgets('切换标签各自恢复滚动，详情接收参数且返回后位置不变', (tester) async {
    final scrollController = ScrollController();
    addTearDown(scrollController.dispose);
    Map<String, String?>? detail;
    await _mount(
      tester,
      scrollController: scrollController,
      onDetail: (parameters) => detail = parameters,
    );

    await tester.drag(_wall, const Offset(0, -620));
    await tester.pumpAndSettle();
    final combinedOffset = scrollController.offset;
    expect(combinedOffset, greaterThan(0));

    await tester.tap(_category('电影'));
    await tester.pumpAndSettle();
    expect(scrollController.offset, 0);
    expect(find.text('tmdbMovies 1-1'), findsOneWidget);
    expect(find.text('doubanGlobal 1-1'), findsNothing);
    await tester.drag(_wall, const Offset(0, -360));
    await tester.pumpAndSettle();
    final moviesOffset = scrollController.offset;
    expect(moviesOffset, greaterThan(0));

    await tester.tap(find.text('综合'));
    await tester.pumpAndSettle();
    expect(scrollController.offset, closeTo(combinedOffset, 1));
    await tester.tap(_category('电影'));
    await tester.pumpAndSettle();
    expect(scrollController.offset, closeTo(moviesOffset, 1));

    final poster = _cards.hitTestable().first;
    final item = tester.widget<RecommendItemCard>(poster).item!;
    await tester.tap(poster);
    await tester.pumpAndSettle();
    expect(find.text('返回推荐'), findsOneWidget);
    expect(detail, {
      'path': '${item.mediaid_prefix}:${item.media_id}',
      'title': item.title,
      'year': '2026',
      'type_name': '电影',
    });

    await tester.tap(find.text('返回推荐'));
    await tester.pumpAndSettle();
    expect(scrollController.offset, closeTo(moviesOffset, 1));
    expect(find.text(item.title!).hitTestable(), findsOneWidget);

    await tester.tap(_category('电视剧'));
    await tester.pumpAndSettle();
    expect(find.text('doubanGlobal 1-1'), findsOneWidget);
    expect(find.text('tmdbSeries 1-1'), findsOneWidget);
    expect(find.text('tmdbMovies 1-1'), findsNothing);
  });

  testWidgets('主界面只显示图标，仪表盘居中，分类紧贴底栏，末排与已到底完整可见', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.padding = const FakeViewPadding(bottom: 24, top: 30);
    addTearDown(tester.view.reset);
    final feed = RecommendFeed(
      loadPage: _stablePage,
      now: () => DateTime(2026, 11),
    );
    addTearDown(feed.dispose);
    Get.put<IosWidgetNavigationService>(IosWidgetNavigationService());
    Get.put<RecommendController>(_FixedRecommendations(feed));
    await tester.pumpWidget(
      GetMaterialApp(
        theme: AppTheme.darkTheme.copyWith(platform: TargetPlatform.android),
        home: const Index(initialIndex: 2),
      ),
    );
    await tester.pumpAndSettle();

    final nav = find
        .ancestor(of: find.byTooltip('推荐'), matching: find.byType(Row))
        .first;
    final bar = find.byType(TabBar);
    final glass = find.byType(FloatingGlassSurface);
    expect(glass, findsNWidgets(2));
    final colors = tester
        .widgetList<DecoratedBox>(
          find.descendant(of: glass, matching: find.byType(DecoratedBox)),
        )
        .map((box) => (box.decoration as BoxDecoration).color)
        .toList();
    expect(colors.where((color) => color?.a == 0.78), hasLength(2));
    expect(
      find.descendant(of: glass, matching: find.byType(BackdropFilter)),
      findsNWidgets(2),
    );
    final navOutline = find
        .ancestor(of: nav, matching: find.byType(Container))
        .first;
    expect(tester.getBottomLeft(bar).dy, closeTo(tester.getTopLeft(nav).dy, 1));
    expect(tester.getRect(bar).left, tester.getRect(navOutline).left);
    expect(tester.getRect(bar).right, tester.getRect(navOutline).right);
    expect(tester.getCenter(find.byTooltip('仪表盘')).dx, 195);
    const labels = ['日历', 'AI', '仪表盘', '推荐', '搜索'];
    final centers = labels
        .map((label) => tester.getCenter(find.byTooltip(label)).dx)
        .toList();
    expect(centers, orderedEquals(centers.toList()..sort()));
    for (final label in labels) {
      expect(
        find.descendant(of: nav, matching: find.text(label)),
        findsNothing,
      );
      final target = find.byTooltip(label);
      expect(tester.getSize(target).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(target).width, greaterThanOrEqualTo(48));
      expect(
        tester
            .getCenter(find.descendant(of: target, matching: find.byType(Icon)))
            .dy,
        tester.getCenter(nav).dy,
      );
      final semantics = tester.getSemantics(find.bySemanticsLabel(label));
      expect(
        semantics.flagsCollection.isSelected,
        label == '推荐' ? Tristate.isTrue : Tristate.isFalse,
      );
    }

    await tester.drag(_wall, const Offset(0, -24000));
    await tester.pumpAndSettle();
    final end = find.text('已到底').hitTestable();
    expect(end, findsOneWidget);
    expect(tester.getBottomLeft(end).dy, lessThan(tester.getTopLeft(bar).dy));
    expect(
      tester.getBottomLeft(_cards.hitTestable().last).dy,
      lessThan(tester.getTopLeft(bar).dy),
    );
    Get.find<AppService>().hideBottomNavBar.value = true;
    await tester.pumpAndSettle();
    expect(find.byTooltip('推荐'), findsNothing);
    expect(tester.getBottomLeft(bar).dy, closeTo(844 - 24, 1));
    expect(find.text('已到底').hitTestable(), findsOneWidget);

    tester.view.physicalSize = const Size(800, 844);
    tester.view.padding = const FakeViewPadding(left: 42, bottom: 24);
    Get.find<AppService>().hideBottomNavBar.value = false;
    await tester.pumpAndSettle();
    expect(tester.getSize(bar).width, 460);
    expect(tester.getRect(bar).left, tester.getRect(navOutline).left);
    expect(tester.getRect(bar).right, tester.getRect(navOutline).right);
    expect(tester.takeException(), isNull);
  });

  testWidgets('长按海报可查看简介、榜单来源和既有操作', (tester) async {
    await _mount(tester, platform: TargetPlatform.iOS);

    final anchor = tester.getRect(_cards.first);
    await tester.longPress(_cards.first);
    await tester.pumpAndSettle();
    expect(tester.getRect(_cards.first), anchor);
    expect(find.text('榜单作品简介').hitTestable(), findsWidgets);
    expect(find.text('豆瓣').hitTestable(), findsOneWidget);
    expect(find.text('订阅').hitTestable(), findsOneWidget);
    expect(find.text('搜索').hitTestable(), findsOneWidget);
    final decoratedText = tester
        .widgetList<RichText>(find.byType(RichText))
        .where(
          (text) => [
            '榜单作品简介',
            '豆瓣',
            '订阅',
            '搜索',
            '从浏览推荐中删除',
            'doubanMovies 1-1',
          ].contains(text.text.toPlainText()),
        );
    for (final text in decoratedText) {
      expect(text.text.style?.decoration, isNot(TextDecoration.underline));
    }
    final subscribe = find.text('订阅').hitTestable();
    await tester.tap(subscribe);
    await tester.pumpAndSettle();
    final sub = Get.find<SubscribeService>() as _FakeSubscribeService;
    expect(sub.toggles, [('douban:111', false)]);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    await tester.longPress(_cards.first);
    await tester.pumpAndSettle();
    final action = find.text('从浏览推荐中删除').hitTestable();
    expect(action, findsOneWidget);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('doubanMovies 1-1'), findsNothing);
    expect(find.text('tmdbMovies 1-1'), findsOneWidget);
  });

  testWidgets('筛选已入库、已订阅和评分，空结果页继续翻页', (tester) async {
    final app = Get.find<AppService>() as _FakeAppService;
    app.hasRecommendSession = true;
    final sub = Get.find<SubscribeService>() as _FakeSubscribeService;
    sub.libraryAnswers['已入库作品'] = true;
    sub.subscribedKeys.add('douban:12');
    const template = RecommendApiItem(
      year: '2026',
      type: '电视剧',
      source: 'douban',
    );
    final pages = <int>[];
    await _mount(
      tester,
      width: 320,
      loadPage: (source, page) async {
        if (source != RecommendFeedSource.doubanDomestic) {
          return (items: <RecommendApiItem>[], hasMore: false);
        }
        pages.add(page);
        return (
          items: switch (page) {
            1 => [
              template.copyWith(
                title: '已入库作品',
                douban_id: '11',
                vote_average: 9,
              ),
              template.copyWith(
                title: '已订阅作品',
                douban_id: '12',
                vote_average: 9,
              ),
              template.copyWith(
                title: '低分作品',
                douban_id: '13',
                vote_average: 4,
              ),
              template.copyWith(title: '缺评分作品', douban_id: '14'),
              template.copyWith(
                title: '低分作品二',
                douban_id: '15',
                vote_average: 4,
              ),
              template.copyWith(
                title: '低分作品三',
                douban_id: '16',
                vote_average: 4,
              ),
              for (var rank = 17; rank <= 18; rank++)
                template.copyWith(
                  title: '低分作品 $rank',
                  douban_id: '$rank',
                  vote_average: 4,
                ),
            ],
            _ => [
              template.copyWith(
                title: '第二页合格作品',
                douban_id: '21',
                vote_average: 8,
              ),
            ],
          },
          hasMore: page == 1,
        );
      },
    );
    await tester.tap(_category('国产'));
    await tester.pumpAndSettle();
    expect(pages, [1]);
    final entry = find.byTooltip('浏览推荐筛选').hitTestable();
    expect(entry, findsOneWidget);
    await tester.tap(entry);
    await tester.pumpAndSettle();
    await tester.tap(find.text('过滤已入库'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('过滤已订阅'));
    await tester.pumpAndSettle();
    tester.widget<Slider>(find.byType(Slider)).onChanged!(7);
    await tester.pumpAndSettle();
    await tester.tap(find.text('应用'));
    await tester.pumpAndSettle();
    expect(pages, [1, 2]);
    expect(find.text('第二页合格作品').hitTestable(), findsOneWidget);
    expect(find.text('已入库作品'), findsNothing);
    expect(find.text('已订阅作品'), findsNothing);
    expect(find.text('低分作品'), findsNothing);
    expect(find.text('缺评分作品'), findsNothing);
    await tester.longPress(find.text('第二页合格作品').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('从浏览推荐中删除').hitTestable(), findsOneWidget);
    expect(find.text('已入库作品', skipOffstage: false), findsNothing);
    expect(find.text('已订阅作品', skipOffstage: false), findsNothing);
  });

  testWidgets(
    '日历图标跨年和回到前台时更新，榜单请求和当前标签不变',
    (tester) async {
      var now = DateTime(2026, 12, 31, 23, 59, 55).toUtc();
      final loads = <RecommendFeedSource>[];
      final feed = RecommendFeed(
        loadPage: (source, page) {
          loads.add(source);
          return _stablePage(source, page);
        },
        now: () => now,
      );
      addTearDown(feed.dispose);
      Get.put<IosWidgetNavigationService>(IosWidgetNavigationService());
      Get.put<RecommendController>(_FixedRecommendations(feed));
      final calendar = _RestrictedCalendar();
      Get.put<MultifunctionController>(calendar);

      final ios = defaultTargetPlatform == TargetPlatform.iOS;
      Offset? unselectedDateOffset;
      final nativeConfigs = <Map>[];
      late MethodChannel viewChannel;
      var createdViews = 0;
      var glassSurfaces = 0;
      if (ios) {
        final messenger = tester.binding.defaultBinaryMessenger;
        const check = MethodChannel('native_liquid_tab_bar');
        messenger.setMockMethodCallHandler(check, (_) async => true);
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
          call,
        ) async {
          if (call.method == 'create') {
            final args = call.arguments as Map;
            if (args['viewType'] == 'NativeGlassSurface') {
              glassSurfaces++;
              expect(
                const StandardMessageCodec().decodeMessage(
                  ByteData.sublistView(args['params'] as Uint8List),
                ),
                false,
              );
              return null;
            }
            createdViews++;
            expect(args['viewType'], 'NativeTabBar');
            final bytes = args['params'] as Uint8List;
            nativeConfigs.add(
              const StandardMessageCodec().decodeMessage(
                    ByteData.sublistView(bytes),
                  )
                  as Map,
            );
            viewChannel = MethodChannel('NativeTabBar_${args['id']}');
            messenger.setMockMethodCallHandler(viewChannel, (update) async {
              expect(update.method, 'update');
              nativeConfigs.add(update.arguments as Map);
              return null;
            });
            addTearDown(
              () => messenger.setMockMethodCallHandler(viewChannel, null),
            );
          }
          return null;
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(check, null);
          messenger.setMockMethodCallHandler(
            SystemChannels.platform_views,
            null,
          );
        });
      }
      await tester.pumpWidget(
        GetMaterialApp(
          home: Index(initialTab: MainTab.recommend, now: () => now),
        ),
      );
      await tester.pumpAndSettle();
      if (ios) {
        final categories = tester.getRect(find.byType(TabBar));
        final surface = find.byWidgetPredicate(
          (widget) =>
              widget is UiKitView && widget.viewType == 'NativeGlassSurface',
        );
        expect(
          tester.widget<UiKitView>(surface).hitTestBehavior,
          PlatformViewHitTestBehavior.transparent,
        );
        expect(tester.getRect(surface).center, categories.center);
        expect(tester.getSize(surface).height, 51);
        expect(glassSurfaces, 1);
        expect(categories.left, 20);
        expect(
          categories.right,
          tester.view.physicalSize.width / tester.view.devicePixelRatio - 20,
        );
        final tabBar = tester.widget<TabBar>(find.byType(TabBar));
        expect(tabBar.indicator, isA<BoxDecoration>());
        await tester.tap(_category('电影'));
        await tester.pumpAndSettle();
        expect(tabBar.controller?.index, RecommendFeedTab.movies.index + 1);
        await tester.drag(
          find.byType(TabBarView),
          Offset(categories.width * 0.8, 0),
        );
        await tester.pumpAndSettle();
        expect(tabBar.controller?.index, RecommendFeedTab.combined.index + 1);
      }
      void expectDay(int day, {MainTab selected = MainTab.recommend}) {
        if (ios) {
          expect(nativeConfigs.last['labels'], ['日历', 'AI', '仪表盘', '推荐', '搜索']);
          expect(nativeConfigs.last['showLabels'], isFalse);
          expect(nativeConfigs.last['calendarDays'], [day, 0, 0, 0, 0]);
          expect(nativeConfigs.last['selectedIndex'], selected.index);
          expect(createdViews, 1);
        } else {
          final tab = find.byTooltip('日历');
          final date = find.descendant(of: tab, matching: find.text('$day'));
          final icon = find.descendant(of: tab, matching: find.byType(Icon));
          expect(date, findsOneWidget);
          final offset = tester.getTopLeft(date) - tester.getTopLeft(icon);
          expect(offset.dy, 12);
          if (selected == MainTab.calendar) {
            expect(offset, unselectedDateOffset);
          } else {
            unselectedDateOffset = offset;
          }
        }
        expect(
          selected == MainTab.calendar
              ? find.text('当前账号没有订阅权限').hitTestable()
              : _category('综合').hitTestable(),
          findsOneWidget,
        );
        expect(loads, unorderedEquals(RecommendFeedTab.combined.sources));
      }

      Future<void> selectCalendar() async {
        if (ios) {
          await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
            viewChannel.name,
            viewChannel.codec.encodeMethodCall(
              MethodCall('valueChanged', {'index': MainTab.calendar.index}),
            ),
            (_) {},
          );
        } else {
          await tester.tap(find.byTooltip('日历'));
        }
        await tester.pumpAndSettle();
      }

      expectDay(31);
      now = DateTime(2027, 1, 1).toUtc();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expectDay(1);

      await selectCalendar();
      expectDay(1, selected: MainTab.calendar);
      expect(calendar.refreshes, 1);
      await selectCalendar();
      expect(calendar.refreshes, 1);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = DateTime(2027, 1, 4, 14).toUtc();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expectDay(4, selected: MainTab.calendar);
      expect(calendar.refreshes, 1);
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('$platform 分类条贴着主底栏，点按和左右滑动同步，取消滑动不加载相邻榜单', (tester) async {
      final loads = <RecommendFeedSource>[];
      final floating = platform == TargetPlatform.android ? 74.0 : 0.0;
      final padding = platform == TargetPlatform.iOS ? 83.0 : 24.0;
      tester.view.padding = FakeViewPadding(bottom: padding);
      addTearDown(tester.view.resetPadding);
      await _mount(
        tester,
        platform: platform,
        floatingBarInset: floating,
        loadPage: (source, page) {
          loads.add(source);
          return _stablePage(source, page);
        },
      );
      final categories = find.byType(TabBar);
      final seriesTarget = tester.getRect(find.widgetWithText(Tab, '电视剧'));
      final tabStrip = find
          .ancestor(of: categories, matching: find.byType(Stack))
          .first;
      final track = tester
          .widget<Stack>(tabStrip)
          .children
          .whereType<Positioned>()
          .singleWhere((child) => child.height != null);
      expect(track.height, 51);
      expect(seriesTarget.height, 66);
      expect(
        tester.getBottomLeft(categories).dy,
        closeTo(844 - padding - floating, 1),
      );
      expect(loads, unorderedEquals(RecommendFeedTab.combined.sources));
      final view = find.byType(TabBarView);
      int index() => tester.widget<TabBar>(categories).controller!.index;

      await tester.tapAt(Offset(seriesTarget.center.dx, seriesTarget.top + 5));
      await tester.pumpAndSettle();
      expect(index(), RecommendFeedTab.series.index + 1);
      final drag = await tester.startGesture(tester.getCenter(view));
      await drag.moveBy(const Offset(-60, 0));
      await tester.pump();
      await drag.moveBy(const Offset(60, 0));
      await drag.up();
      await tester.pumpAndSettle();
      expect(index(), RecommendFeedTab.series.index + 1);
      expect(loads, isNot(contains(RecommendFeedSource.doubanAnimation)));

      await tester.drag(view, const Offset(-315, 15));
      await tester.pumpAndSettle();
      expect(index(), RecommendFeedTab.animation.index + 1);
      expect(find.text('doubanAnimation 1-1').hitTestable(), findsOneWidget);
      expect(
        loads.where((s) => s == RecommendFeedSource.doubanAnimation),
        hasLength(1),
      );
      expect(loads, isNot(contains(RecommendFeedSource.doubanDomestic)));
      await tester.drag(view, const Offset(310, -12));
      await tester.pumpAndSettle();
      expect(index(), RecommendFeedTab.series.index + 1);
      expect(find.text('tmdbSeries 1-1').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('满屏只在接近底部时自动续页，到底后不再请求', (tester) async {
    const pagingSource = RecommendFeedSource.doubanMovies;
    final requested = <int>[];
    await _mount(
      tester,
      loadPage: (source, page) async {
        if (source == pagingSource) requested.add(page);
        return (
          items: [
            for (var rank = 1; rank <= 6; rank++) _item(source, page, rank),
          ],
          hasMore: source == pagingSource && page < 3,
        );
      },
    );

    expect(requested, [1]);
    await tester.drag(_wall, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(requested, [1]);

    await tester.drag(_wall, const Offset(0, -6000));
    await tester.pumpAndSettle();
    expect(requested, [1, 2]);
    await tester.drag(_wall, const Offset(0, -1600));
    await tester.pumpAndSettle();
    expect(requested, [1, 2, 3]);
    await tester.drag(_wall, const Offset(0, -1600));
    await tester.pumpAndSettle();
    expect(requested, [1, 2, 3]);
    expect(find.text('已到底').hitTestable(), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
  });

  testWidgets('宽屏短页自动补足视口，填满后停止自动预取', (tester) async {
    const pagingSource = RecommendFeedSource.doubanMovies;
    final requested = <int>[];
    await _mount(
      tester,
      width: 1024,
      loadPage: (source, page) async {
        if (source == pagingSource) requested.add(page);
        return (
          items: [
            for (var rank = 1; rank <= (page == 1 ? 1 : 4); rank++)
              _item(source, page, rank),
          ],
          hasMore: source == pagingSource,
        );
      },
    );

    expect(requested, [1, 2, 3]);
    expect(find.text('doubanMovies 3-1'), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    expect(requested, [1, 2, 3]);
  });

  testWidgets('新鲜首屏缓存已占满视口时，打开页面不请求榜单', (tester) async {
    final requested = <(RecommendFeedSource, int)>[];
    await _mount(
      tester,
      storage: _CachedFirstPages(),
      loadPage: (source, page) {
        requested.add((source, page));
        return _stablePage(source, page);
      },
    );

    expect(find.text('doubanMovies 1-1').hitTestable(), findsOneWidget);
    expect(requested, isEmpty);
    await tester.drag(_wall, const Offset(0, -1800));
    await tester.pumpAndSettle();
    expect(requested, [(RecommendFeedSource.doubanMovies, 2)]);
  });

  testWidgets('墙顶下拉刷新，重新读取各榜单第一页', (tester) async {
    final requested = <(RecommendFeedSource, int)>[];
    await _mount(
      tester,
      loadPage: (source, page) {
        requested.add((source, page));
        return _stablePage(source, page);
      },
    );

    final firstPages = [
      for (final source in RecommendFeedTab.combined.sources) (source, 1),
    ];
    expect(requested, unorderedEquals(firstPages));
    await tester.drag(_wall, const Offset(0, 350));
    await tester.pumpAndSettle();
    expect(requested.skip(firstPages.length), unorderedEquals(firstPages));
  });

  testWidgets('多页筛选为空时限制自动连读，再次上滑从后续页继续', (tester) async {
    final requested = <int>[];
    await _mount(
      tester,
      loadPage: (source, page) async {
        if (source != RecommendFeedSource.tmdbMovies) {
          return (items: const <RecommendApiItem>[], hasMore: false);
        }
        requested.add(page);
        return (
          items: [_item(source, page, 1).copyWith(year: '2020')],
          hasMore: true,
        );
      },
    );

    final pausedAt = requested.length;
    expect(pausedAt, inInclusiveRange(4, 9));
    expect(find.text('上滑继续浏览'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(requested, hasLength(pausedAt));

    await tester.drag(_wall, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(requested.length, inInclusiveRange(pausedAt + 1, pausedAt + 6));
    expect(requested, List.generate(requested.length, (index) => index + 1));
    expect(find.text('上滑继续浏览'), findsOneWidget);
    expect(find.text('加载更多'), findsNothing);
  });

  testWidgets('源端重复回传同一组海报时，未填满视口也结束自动请求', (tester) async {
    const pagingSource = RecommendFeedSource.doubanMovies;
    final requested = <int>[];
    await _mount(
      tester,
      loadPage: (source, page) async {
        if (source != pagingSource) {
          return (items: const <RecommendApiItem>[], hasMore: false);
        }
        requested.add(page);
        return (items: [_item(source, 1, 1)], hasMore: true);
      },
    );

    expect(_cards, findsOneWidget);
    final boundedRequests = requested.length;
    expect(boundedRequests, inInclusiveRange(2, 7));
    await tester.pump(const Duration(seconds: 5));
    expect(requested, hasLength(boundedRequests));
    expect(find.text('加载更多'), findsNothing);
  });

  testWidgets('离开推荐主入口时停止后台续页，返回后可继续滑动', (tester) async {
    const pagingSource = RecommendFeedSource.doubanMovies;
    final requested = <int>[];
    final pageTwo = Completer<FeedPage>();
    final index = ValueNotifier(0);
    addTearDown(index.dispose);
    await _mount(
      tester,
      wrapHome: (page) => ValueListenableBuilder(
        valueListenable: index,
        builder: (context, active, child) => IndexedStack(
          index: active,
          children: [
            child!,
            const Scaffold(body: Text('其他入口')),
          ],
        ),
        child: page,
      ),
      loadPage: (source, page) async {
        if (source == pagingSource) {
          requested.add(page);
          if (page == 2) return pageTwo.future;
        }
        return (
          items: [
            for (var rank = 1; rank <= 3; rank++) _item(source, page, rank),
          ],
          hasMore: source == pagingSource && page < 3,
        );
      },
    );

    await tester.drag(_wall, const Offset(0, -2400));
    await tester.pump();
    expect(requested, [1, 2]);
    index.value = 1;
    await tester.pump();
    pageTwo.complete((items: [_item(pagingSource, 2, 1)], hasMore: true));
    await tester.pumpAndSettle();
    expect(requested, [1, 2]);

    index.value = 0;
    await tester.pumpAndSettle();
    expect(requested, [1, 2]);
    await tester.drag(_wall, const Offset(0, -480));
    await tester.pumpAndSettle();
    expect(requested, [1, 2, 3]);
  });

  testWidgets('下滑分页部分失败时保留海报，并可重试失败的页', (tester) async {
    const first = RecommendFeedSource.doubanMovies;
    const failing = RecommendFeedSource.tmdbMovies;
    final requested = <(RecommendFeedSource, int)>[];
    var shouldFail = true;
    await _mount(
      tester,
      loadPage: (source, page) async {
        requested.add((source, page));
        if (source == failing && page == 2 && shouldFail) {
          throw StateError('榜单请求失败');
        }
        return (
          items: [
            _item(source, page, 1),
            if (page == 1) _item(source, page, 2),
          ],
          hasMore: source == first ? page < 3 : page == 1 && source == failing,
        );
      },
    );

    expect(requested, hasLength(4));
    await tester.drag(_wall, const Offset(0, -1200));
    await tester.pumpAndSettle();
    expect(
      requested.skip(4).take(2),
      unorderedEquals([(first, 2), (failing, 2)]),
    );
    expect(find.text('doubanMovies 2-1'), findsOneWidget);

    final retry = find.text('重试');
    await tester.scrollUntilVisible(
      retry,
      220,
      scrollable: find.descendant(of: _wall, matching: find.byType(Scrollable)),
    );
    await tester.pumpAndSettle();
    expect(find.text('部分榜单加载失败，请重试').hitTestable(), findsOneWidget);
    expect(requested.where((call) => call == (first, 3)), hasLength(1));
    expect(requested.where((call) => call == (failing, 2)), hasLength(1));
    expect(find.text('加载更多'), findsNothing);

    shouldFail = false;
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(requested.where((call) => call == (failing, 2)), hasLength(2));
    expect(find.text('tmdbMovies 2-1'), findsOneWidget);
    expect(retry, findsNothing);
  });

  for (final textScale in [1.0, 1.5, 2.0]) {
    testWidgets('字号倍率 $textScale 下六个入口全宽可见、可点且对齐底栏', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 844);
      addTearDown(tester.view.reset);
      final feed = RecommendFeed(loadPage: _stablePage, now: DateTime.now);
      addTearDown(feed.dispose);
      Get.put<IosWidgetNavigationService>(IosWidgetNavigationService());
      Get.put<RecommendController>(_FixedRecommendations(feed));
      Get.put<DiscoverController>(_FixedDiscover());
      await tester.pumpWidget(
        GetMaterialApp(
          theme: AppTheme.lightTheme.copyWith(platform: TargetPlatform.android),
          home: const Index(initialTab: MainTab.recommend),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final bar = find.byType(TabBar);
      final nav = find
          .ancestor(of: find.byTooltip('推荐'), matching: find.byType(Row))
          .first;
      final labels = [
        find.byIcon(Icons.explore_outlined),
        for (final label in ['综合', '电影', '电视剧', '动漫', '国产']) _category(label),
      ];
      final tabs = find.descendant(of: bar, matching: find.byType(Tab));
      for (final width in [320.0, 375.0, 390.0, 640.0]) {
        tester.view.physicalSize = Size(width, 844);
        await tester.pumpAndSettle();
        final barRect = tester.getRect(bar);
        final navRect = tester.getRect(nav);
        final tabBar = tester.widget<TabBar>(bar);
        expect(tabBar.isScrollable, isFalse);
        expect(barRect.left, closeTo(navRect.left, 0.01), reason: '宽度 $width');
        expect(
          barRect.right,
          closeTo(navRect.right, 0.01),
          reason: '宽度 $width',
        );
        for (final (index, label) in labels.indexed) {
          final labelRect = tester.getRect(label);
          final slot = tester.getRect(tabs.at(index));
          expect(slot.height, greaterThanOrEqualTo(51));
          expect(labelRect.width, greaterThan(0));
          expect(labelRect.left, greaterThanOrEqualTo(slot.left - 0.01));
          expect(labelRect.right, lessThanOrEqualTo(slot.right + 0.01));
          expect(labelRect.left, greaterThanOrEqualTo(barRect.left));
          expect(labelRect.right, lessThanOrEqualTo(barRect.right));
          expect(label.hitTestable(), findsOneWidget);
          await tester.tap(label);
          await tester.pumpAndSettle();
          expect(tabBar.controller?.index, index, reason: '宽度 $width');
        }
        expect(find.text('doubanDomestic 1-1'), findsOneWidget);
        await tester.drag(find.byType(TabBarView), Offset(width * 0.8, 0));
        await tester.pumpAndSettle();
        expect(tabBar.controller?.index, RecommendFeedTab.animation.index + 1);
        expect(find.text('doubanAnimation 1-1'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
