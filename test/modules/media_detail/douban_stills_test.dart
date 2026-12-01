import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:moviepilot_mobile/services/api_response_interceptors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moviepilot_mobile/modules/media_detail/services/douban_stills_service.dart';
import 'package:moviepilot_mobile/modules/media_detail/utils/douban_id_resolver.dart';
import 'package:moviepilot_mobile/modules/media_detail/widgets/douban_stills_section.dart';
import 'package:moviepilot_mobile/theme/app_theme.dart';

const scope = 'https://mp.example|5|movie|123';
DoubanStill still(int n) => (
  id: 'still$n.jpg',
  thumb: 'https://image.tmdb.org/t/p/w500/still$n.jpg',
  large: 'https://image.tmdb.org/t/p/original/still$n.jpg',
);

Future<void> seedImage(DoubanStill photo, {required bool full}) async {
  final provider = CachedNetworkImageProvider(
    full ? photo.large : photo.thumb,
    cacheKey: 'tmdb-still|$scope|${photo.id}|${full ? 'large' : 'thumb'}',
  );
  final key = await ResizeImage.resizeIfNeeded(
    full ? null : 440,
    null,
    provider,
  ).obtainKey(ImageConfiguration.empty);
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawColor(Colors.amber, ui.BlendMode.src);
  final img = rec.endRecording().toImageSync(3, 3);
  PaintingBinding.instance.imageCache.putIfAbsent(
    key,
    () =>
        OneFrameImageStreamCompleter(SynchronousFuture(ImageInfo(image: img))),
  );
}

Widget app(StillsLoader fn, {double before = 0}) => MaterialApp(
  theme: AppTheme.lightTheme,
  home: Scaffold(
    body: SingleChildScrollView(
      child: Column(
        children: [
          SizedBox(height: before, width: double.infinity),
          DoubanStillsSection(
            imageScope: scope,
            load: fn,
            heading: (title) => Text(title),
          ),
          const SizedBox(height: 800),
        ],
      ),
    ),
  ),
);
void main() {
  test('TMDB 仅接收官方图片；只有发向 MP 的资源请求附带 Cookie', () {
    final ok = still(1);
    const webp = 'https://image.tmdb.org/t/p/w300/episode.webp';
    final payload = {
      'photos': [
        {'id': ok.id, 'thumb': ok.thumb, 'large': ok.large},
        {'id': 'episode.webp', 'thumb': webp},
        {
          'id': 'bad.jpg',
          'thumb': 'https://image.tmdb.org.example/t/p/w500/bad.jpg',
        },
        {
          'id': 'bad.jpg',
          'thumb': 'https://sample@image.tmdb.org/t/p/w500/bad.jpg',
        },
        {'id': '../other.jpg', 'thumb': ok.thumb},
        {'id': 'bad.jpg', 'thumb': 'https://img1.doubanio.com/t1.webp'},
      ],
      'has_more': false,
    };
    expect(DoubanStillsPage.parse(payload, 0).photos, [
      ok,
      (id: 'episode.webp', thumb: webp, large: webp),
    ]);
    final req = tmdbStillProxy(
      ok.thumb,
      baseUrl: 'https://mp.example/prefix',
      cookie: 'qa_resource=example',
    );
    final uri = Uri.parse(req!.url);
    expect(uri.origin, 'https://mp.example');
    expect(uri.path, '/prefix/api/v1/system/cache/image');
    expect(uri.queryParameters, {'url': ok.thumb});
    expect(req.headers, {'cookie': 'qa_resource=example'});
    expect(
      tmdbStillProxy(ok.large, baseUrl: 'https://mp.example', cookie: null),
      isNull,
    );
    expect(
      tmdbStillProxy(
        'https://img1.doubanio.com/t1.webp',
        baseUrl: 'https://mp.example',
        cookie: 'qa_resource=example',
      ),
      isNull,
    );
  });

  testWidgets('首次读 TMDB，接口故障可重试', (tester) async {
    final refreshes = <bool>[];
    await seedImage(still(1), full: false);
    await tester.pumpWidget(
      app((start, refresh) async {
        refreshes.add(refresh);
        if (!refresh) throw StateError('offline');
        return DoubanStillsPage([still(1)], null);
      }),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('重试加载剧照'));
    await tester.pumpAndSettle();
    expect(refreshes, [false, true]);
    expect(find.text('TMDB 剧照'), findsOneWidget);
    expect(find.text('去豆瓣看剧照'), findsNothing);
  });

  test('直接载荷和 V3 信封经过真实的 ApiClient 拦截器均可读取', () async {
    final payload = {
      'photos': [
        {'id': still(2).id, 'thumb': still(2).thumb, 'large': still(2).large},
      ],
      'has_more': false,
    };
    for (final body in [
      payload,
      {'success': true, 'message': '', 'data': payload},
    ]) {
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (opts, handler) => handler.resolve(
              Response<dynamic>(
                requestOptions: opts,
                statusCode: 200,
                data: body,
              ),
              true,
            ),
            onResponse: unwrapV3EnvelopeOnResponse,
          ),
        );
      final response = await dio.get<dynamic>(
        '/api/v1/plugin/DoubanStills/tmdb_photos',
      );
      expect(DoubanStillsPage.parse(response.data, 0).photos, [still(2)]);
      dio.close();
    }
  });
  test('无年份、未知类型和同年同名作品不自动匹配剧照', () {
    final item = {
      'title': '同名',
      'year': '2025',
      'type': 'movie',
      'douban_id': '12',
    };
    String? pick(List<dynamic> items, {String? year = '2025'}) =>
        pickStillsSubject(
          items: items,
          title: '同名',
          year: year,
          typeName: '电影',
        );
    expect(pick([item]), '12');
    expect(pick([item], year: null), isNull);
    expect(
      pick([
        {...item, 'type': null},
      ]),
      isNull,
    );
    expect(
      pick([
        item,
        {...item, 'douban_id': '33'},
      ]),
      isNull,
    );
    expect(pick([item, item]), '12');
  });
  testWidgets('视口附近才首次读取，接口故障显示重试', (tester) async {
    final starts = <int>[];
    await tester.pumpWidget(
      app((start, refresh) async {
        starts.add(start);
        throw StateError('offline');
      }, before: 1600),
    );
    await tester.pump();
    expect(starts, isEmpty);
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -1250),
    );
    await tester.pumpAndSettle();
    expect(starts, [0]);
    expect(find.text('重试加载剧照'), findsOneWidget);
  });
  testWidgets('缓存图片单独失败时请求新链接，仍可点击其他图片', (tester) async {
    for (var i = 1; i <= 3; i++) {
      await seedImage(still(i), full: false);
    }
    final refreshes = <bool>[];
    await tester.pumpWidget(
      app((start, refresh) async {
        refreshes.add(refresh);
        return DoubanStillsPage(
          [still(1), still(2), still(3)],
          null,
          fromCache: !refresh,
        );
      }),
    );
    await tester.pumpAndSettle();
    final images = tester
        .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
        .toList();
    expect(images.every((image) => image.httpHeaders == null), isTrue);
    final image = images.first;
    image.errorWidget!(
      tester.element(find.byType(CachedNetworkImage).first),
      image.imageUrl,
      StateError('blocked'),
    );
    await tester.pump();
    await tester.pumpAndSettle();
    expect(refreshes, [false, true]);
    expect(find.byType(CachedNetworkImage), findsNWidgets(2));
    expect(find.text('去豆瓣看剧照'), findsNothing);
  });
  testWidgets('全屏跟随可用相片，同一地址复用缩略图缓存，最后一张失效仍可关闭', (tester) async {
    final same = (
      id: still(2).id,
      thumb: still(2).thumb,
      large: still(2).thumb,
    );
    await seedImage(still(1), full: false);
    await seedImage(same, full: false);
    await tester.pumpWidget(
      app((s, r) async => DoubanStillsPage([still(1), same], null)),
    );
    await tester.pumpAndSettle();
    final finder = find.byType(CachedNetworkImage);
    final thumbs = tester.widgetList<CachedNetworkImage>(finder).toList();
    final ctx = tester.element(finder.first);
    await tester.tap(find.bySemanticsLabel('查看第 2 张剧照'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widgetList<CachedNetworkImage>(finder)
          .firstWhere((w) => w.imageUrl == same.large)
          .cacheKey,
      thumbs[1].cacheKey,
    );
    thumbs[0].errorWidget!(ctx, thumbs[0].imageUrl, '418');
    await tester.pumpAndSettle();
    expect(find.text('TMDB 剧照 · 1'), findsOneWidget);
    thumbs[1].errorWidget!(ctx, thumbs[1].imageUrl, '418');
    await tester.pumpAndSettle();
    expect(find.byType(PageView), findsNothing);
    expect(find.text('重试加载剧照').hitTestable(), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.text('重试加载剧照'), findsOneWidget);
  });
  testWidgets(
    'Android 双指缩放、单指平移，缩回后支持八向退出',
    (tester) async {
      for (var i = 1; i <= 3; i++) {
        await seedImage(still(i), full: false);
        await seedImage(still(i), full: true);
      }
      await tester.pumpWidget(
        app(
          (s, r) async =>
              DoubanStillsPage([still(1), still(2), still(3)], null),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> open() async {
        await tester.tap(find.bySemanticsLabel('查看第 2 张剧照'));
        await tester.pumpAndSettle();
      }

      await open();
      final page = find.byType(PageView);
      final center = tester.getCenter(page);
      final controller = tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!;
      Future<void> pinch(double start, double end) async {
        final left = await tester.startGesture(center - Offset(start, 0));
        await left.moveBy(const Offset(-24, 0));
        final right = await tester.startGesture(center + Offset(start, 0));
        for (var i = 1; i <= 10; i++) {
          final gap = start + (end - start) * i / 10;
          await left.moveTo(center - Offset(gap, 0));
          await right.moveTo(center + Offset(gap, 0));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await left.up();
        await right.moveBy(const Offset(0, 80));
        await right.up();
        await tester.pumpAndSettle();
      }

      await pinch(35, 150);
      expect(controller.value.getMaxScaleOnAxis(), greaterThan(1.5));
      final translation = controller.value.getTranslation();
      await tester.dragFrom(center, const Offset(80, 60));
      await tester.pumpAndSettle();
      expect(controller.value.getTranslation(), isNot(translation));
      expect(find.text('TMDB 剧照 · 2'), findsOneWidget);
      await pinch(160, 18);
      expect(controller.value.getMaxScaleOnAxis(), closeTo(1, .01));
      for (final direction in [
        const Offset(0, -130),
        const Offset(0, 130),
        const Offset(-90, -90),
        const Offset(90, -90),
        const Offset(-90, 90),
        const Offset(90, 90),
        const Offset(140, 0),
        const Offset(-140, 0),
      ]) {
        final start = direction.dy == 0
            ? tester.getTopLeft(page) + Offset(direction.dx > 0 ? 70 : 730, 230)
            : center;
        await tester.dragFrom(start, direction);
        await tester.pumpAndSettle();
        expect(
          find.byType(CloseButton),
          findsNothing,
          reason: '退出方向 $direction',
        );
        if (direction != const Offset(-140, 0)) await open();
      }
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets('提示短暂覆盖剧照、渐隐且翻页不重播，手势能穿透提示', (tester) async {
    for (var i = 1; i <= 3; i++) {
      await seedImage(still(i), full: false);
      await seedImage(still(i), full: true);
    }
    await tester.pumpWidget(
      app(
        (s, r) async => DoubanStillsPage([still(1), still(2), still(3)], null),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('查看第 1 张剧照'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    const message = '横滑图片翻页 · 从边缘滑动退出';
    final hint = find.text(message);
    final page = find.byType(PageView);
    final viewer = find.byType(InteractiveViewer);

    expect(tester.getRect(page).contains(tester.getCenter(hint)), isTrue);
    expect(find.bySemanticsLabel(message), findsOneWidget);
    await tester.dragFrom(tester.getCenter(hint), const Offset(-160, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('TMDB 剧照 · 2'), findsOneWidget);
    final before = tester.getRect(viewer.first);
    final image = find.descendant(
      of: viewer.first,
      matching: find.byType(RawImage),
    );
    final imageBefore = tester.getRect(image.first);
    await tester.pump(const Duration(milliseconds: 1850));
    expect(hint, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 100));
    final opacity = tester
        .widget<FadeTransition>(
          find.ancestor(of: hint, matching: find.byType(FadeTransition)).first,
        )
        .opacity
        .value;
    expect(opacity, greaterThan(0));
    expect(opacity, lessThan(1));
    await tester.pump(const Duration(milliseconds: 101));
    expect(hint, findsNothing);
    expect(find.bySemanticsLabel(message), findsNothing);
    expect(tester.getRect(viewer.first), before);
    expect(tester.getRect(image.first), imageBefore);
    await tester.drag(page, const Offset(-160, 0));
    await tester.pumpAndSettle();
    expect(find.text('TMDB 剧照 · 3'), findsOneWidget);
    expect(hint, findsNothing);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('查看第 1 张剧照'));
    await tester.pumpAndSettle();
    expect(hint, findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
  });
  testWidgets('大图跟手移动、背景变淡，短拖回弹，长拖退出', (tester) async {
    await seedImage(still(1), full: false);
    await seedImage(still(1), full: true);
    await tester.pumpWidget(
      app((_, _) async => DoubanStillsPage([still(1)], null)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('查看第 1 张剧照'));
    await tester.pumpAndSettle();

    final page = find.byType(PageView);
    final image = find.descendant(of: page, matching: find.byType(RawImage));
    final original = tester.getRect(image);
    final gesture = await tester.startGesture(original.center);
    const drag = Offset(22, 54);
    await gesture.moveBy(drag);
    await tester.pump();
    expect(tester.getRect(image), original.shift(drag));
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold).last).backgroundColor!.a,
      lessThan(1),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(image), original);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold).last).backgroundColor,
      Colors.black,
    );

    await tester.dragFrom(original.center, const Offset(24, 180));
    await tester.pumpAndSettle();
    expect(page, findsNothing);
  });

  testWidgets('相册铺满安全区、顶部下拖关闭，可续页并定位大图', (tester) async {
    final starts = <int>[];
    for (var i = 1; i <= 7; i++) {
      await seedImage(still(i), full: false);
      await seedImage(still(i), full: true);
    }
    await tester.pumpWidget(
      app((start, r) async {
        starts.add(start);
        return start == 0
            ? DoubanStillsPage(List.generate(6, (i) => still(i + 1)), 32)
            : DoubanStillsPage([still(7)], null);
      }),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('查看第 1 张剧照'));
    await tester.pumpAndSettle();
    expect(starts, [0]);
    await tester.tap(find.byTooltip('全部剧照'));
    await tester.pumpAndSettle();
    expect(starts, [0, 32]);
    expect(tester.getTopLeft(find.byType(ListTile)).dy, 0);
    await tester.drag(find.byType(GridView), const Offset(0, 220));
    await tester.pumpAndSettle();
    expect(find.byType(GridView), findsNothing);
    await tester.tap(find.byTooltip('全部剧照'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('浏览第 7 张剧照'));
    await tester.pumpAndSettle();
    expect(find.text('TMDB 剧照 · 7'), findsOneWidget);
    final shown = tester.widget<CachedNetworkImage>(
      find.byType(CachedNetworkImage).hitTestable().first,
    );
    expect(shown.imageUrl, still(7).large);
  });
  testWidgets('打开缩略图、滑动续页、双击缩放再解除', (tester) async {
    for (int i = 1; i <= 5; i++) {
      await seedImage(still(i), full: false);
      await seedImage(still(i), full: true);
    }
    final starts = <int>[];
    await tester.pumpWidget(
      app((start, refresh) async {
        starts.add(start);
        return start == 0
            ? DoubanStillsPage([still(1), still(2), still(3)], 32)
            : DoubanStillsPage([still(3), still(4), still(5)], null);
      }),
    );
    await tester.pumpAndSettle();
    expect(starts, [0]);
    await tester.tap(find.bySemanticsLabel('查看第 2 张剧照'));
    await tester.pumpAndSettle();
    expect(find.text('TMDB 剧照 · 2'), findsOneWidget);
    final title = tester.element(find.text('TMDB 剧照 · 2'));
    final closeIcon = tester.element(
      find.descendant(
        of: find.byType(CloseButton),
        matching: find.byType(Icon),
      ),
    );
    expect(DefaultTextStyle.of(title).style.color, Colors.white);
    expect(IconTheme.of(closeIcon).color, Colors.white);
    expect(starts, [0, 32]);
    await tester.drag(find.byType(PageView), const Offset(-650, 0));
    await tester.pumpAndSettle();
    expect(find.text('TMDB 剧照 · 3'), findsOneWidget);
    final pos = tester.getCenter(find.byType(PageView));
    Future<void> doubleTap() async {
      await tester.tapAt(pos);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(pos);
      await tester.pumpAndSettle();
    }

    await doubleTap();
    expect(
      tester.widget<PageView>(find.byType(PageView)).physics,
      isA<NeverScrollableScrollPhysics>(),
    );
    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('TMDB 剧照 · 3'), findsOneWidget);
    await doubleTap();
    await tester.drag(find.byType(PageView), const Offset(-650, 0));
    await tester.pumpAndSettle();
    expect(find.text('TMDB 剧照 · 4'), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.text('TMDB 剧照'), findsOneWidget);
  });
}
