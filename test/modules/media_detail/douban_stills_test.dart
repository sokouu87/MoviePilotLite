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
DoubanStill still(int i) => (
  id: '$i',
  thumb: 'https://img1.doubanio.com/t$i.webp',
  large: 'https://img1.doubanio.com/l$i.webp',
);

Future<void> seedImage(DoubanStill photo, {required bool full}) async {
  final provider = CachedNetworkImageProvider(
    full ? photo.large : photo.thumb,
    cacheKey: 'douban-still|$scope|${photo.id}|${full ? 'large' : 'thumb'}',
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
            subject: '123',
            imageScope: scope,
            load: fn,
            heading: const Text('剧照'),
          ),
          const SizedBox(height: 800),
        ],
      ),
    ),
  ),
);
void main() {
  test('仅接受公开的豆瓣 HTTPS 图片，按服务端游标继续', () {
    final page = DoubanStillsPage.parse({
      'photos': [
        {'id': '1', 'thumb': still(1).thumb, 'large': still(1).large},
        {
          'id': '2',
          'thumb': 'https://img1.doubanio.com.example.com/x',
          'large': 'https://password@img1.doubanio.com/x',
        },
        {
          'id': '3',
          'thumb': 'http://img1.doubanio.com/x',
          'large': 'https://img1.doubanio.com:9000/x',
        },
      ],
      'has_more': true,
      'next_start': 32,
    }, 0);
    expect(page.photos, [still(1)]);
    expect(page.nextStart, 32);
    expect(
      DoubanStillsPage.parse({
        'photos': [],
        'has_more': true,
        'next_start': 32,
      }, 32).nextStart,
      isNull,
    );
  });
  test('直接载荷和 V3 信封经过真实的 ApiClient 拦截器均可读取', () async {
    final payload = {
      'photos': [
        {'id': '2', 'thumb': still(2).thumb, 'large': still(2).large},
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
        '/api/v1/plugin/DoubanStills/photos',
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
  testWidgets('视口附近才首次读取，接口故障仅显示外链', (tester) async {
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
    expect(find.text('去豆瓣看剧照'), findsOneWidget);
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
    final same = (id: '2', thumb: still(2).thumb, large: still(2).thumb);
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
    expect(find.text('剧照 · 1'), findsOneWidget);
    thumbs[1].errorWidget!(ctx, thumbs[1].imageUrl, '418');
    await tester.pumpAndSettle();
    expect(find.byType(PageView), findsNothing);
    expect(find.text('去豆瓣看剧照'), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.text('去豆瓣看剧照'), findsOneWidget);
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
    expect(find.text('剧照 · 2'), findsOneWidget);
    final title = tester.element(find.text('剧照 · 2'));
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
    expect(find.text('剧照 · 3'), findsOneWidget);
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
    expect(find.text('剧照 · 3'), findsOneWidget);
    await doubleTap();
    await tester.drag(find.byType(PageView), const Offset(-650, 0));
    await tester.pumpAndSettle();
    expect(find.text('剧照 · 4'), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect(find.text('剧照'), findsOneWidget);
  });
}
