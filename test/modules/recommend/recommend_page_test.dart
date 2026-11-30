import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/modules/recommend/models/recommend_api_item.dart';
import 'package:moviepilot_mobile/modules/recommend/models/recommend_feed.dart';
import 'package:moviepilot_mobile/modules/recommend/pages/recommend_page.dart';
import 'package:moviepilot_mobile/modules/recommend/widgets/recommend_item_card.dart';
import 'package:moviepilot_mobile/modules/subscribe/controllers/subscribe_service.dart';
import 'package:moviepilot_mobile/modules/subscribe/models/subscribe_models.dart';
import 'package:moviepilot_mobile/services/app_service.dart';

class _FakeAppService extends GetxService implements AppService {
  @override
  Future<void> onInit() async => super.onInit();

  @override
  bool get canSearch => true;

  @override
  bool get canSubscribe => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSubscribeService extends GetxService implements SubscribeService {
  final _status = <String, Rxn<SubscribeItem>>{};

  @override
  Rxn<SubscribeItem> subscribeStatusRx(String key) =>
      _status.putIfAbsent(key, Rxn<SubscribeItem>.new);

  @override
  void prefetchSubscribeStatus(String mediaKey, {int? season, String? title}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
  void Function(Map<String, String?>)? onDetail,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 844);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final feed = RecommendFeed(loadPage: loadPage, now: () => DateTime(2026, 11));
  addTearDown(feed.dispose);
  await tester.pumpWidget(
    GetMaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: RecommendPage(feed: feed, scrollController: scrollController),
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

  testWidgets('综合默认打开，五个同级标签按序显示，海报随宽度调整列数', (tester) async {
    await _mount(tester);

    expect(tester.widget<TabBar>(find.byType(TabBar)).controller?.index, 0);
    expect(_tabLabels(tester), ['综合', '热门电影', '热门电视剧', '豆瓣热门动漫', '国产剧集榜']);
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

    await tester.tap(find.text('热门电影'));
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
    await tester.tap(find.text('热门电影'));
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

    await tester.tap(find.text('热门电视剧'));
    await tester.pumpAndSettle();
    expect(find.text('doubanGlobal 1-1'), findsOneWidget);
    expect(find.text('tmdbSeries 1-1'), findsOneWidget);
    expect(find.text('tmdbMovies 1-1'), findsNothing);
  });

  testWidgets('长按海报可查看简介、榜单来源和既有操作', (tester) async {
    await _mount(tester);

    final press = await tester.startGesture(tester.getCenter(_cards.first));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    await press.up();
    await tester.pumpAndSettle();

    expect(find.text('榜单作品简介').hitTestable(), findsWidgets);
    expect(find.text('豆瓣').hitTestable(), findsOneWidget);
    expect(find.text('订阅').hitTestable(), findsOneWidget);
    expect(find.text('搜索').hitTestable(), findsOneWidget);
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
          hasMore: page == 1 && (source == first || source == failing),
        );
      },
    );

    expect(requested, hasLength(4));
    await tester.drag(_wall, const Offset(0, -1200));
    await tester.pumpAndSettle();
    expect(requested.skip(4), unorderedEquals([(first, 2), (failing, 2)]));
    expect(find.text('doubanMovies 2-1'), findsOneWidget);

    final retry = find.text('重试');
    await tester.scrollUntilVisible(
      retry,
      220,
      scrollable: find.descendant(of: _wall, matching: find.byType(Scrollable)),
    );
    await tester.pumpAndSettle();
    expect(find.text('部分榜单加载失败，请重试').hitTestable(), findsOneWidget);

    shouldFail = false;
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(requested.skip(6), [(failing, 2)]);
    expect(find.text('tmdbMovies 2-1'), findsOneWidget);
    expect(retry, findsNothing);
  });

  testWidgets('窄屏双倍文字仍可滑到动漫和国产剧标签', (tester) async {
    await _mount(tester, width: 320, textScale: 2);

    await tester.drag(find.byType(TabBar), const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('国产剧集榜')), findsWidgets);
    await tester.tap(find.text('国产剧榜').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('doubanDomestic 1-1'), findsOneWidget);

    expect(find.bySemanticsLabel(RegExp('豆瓣热门动漫')), findsWidgets);
    await tester.tap(find.text('豆瓣动漫').hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('doubanAnimation 1-1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
