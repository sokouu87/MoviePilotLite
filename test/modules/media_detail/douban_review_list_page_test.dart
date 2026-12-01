import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/modules/media_detail/controllers/media_detail_service.dart';
import 'package:moviepilot_mobile/modules/media_detail/models/douban_comment_models.dart';
import 'package:moviepilot_mobile/modules/media_detail/models/douban_review_list_args.dart';
import 'package:moviepilot_mobile/modules/media_detail/pages/douban_entry_page.dart';
import 'package:moviepilot_mobile/modules/media_detail/pages/douban_review_list_page.dart';
import 'package:moviepilot_mobile/modules/media_detail/widgets/douban_list_item.dart';
import 'package:moviepilot_mobile/utils/douban_web_rules.dart';
// ignore: depend_on_referenced_packages
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

import 'douban_web_fixture.dart';

class FakeReviewService extends GetxService implements MediaDetailService {
  final starts = <int>[];
  bool failNext = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<DoubanReviewPage> getDoubanReviews({
    required String doubanId,
    required String typeName,
    int start = 0,
    int count = 20,
    bool throwOnError = false,
  }) async {
    starts.add(start);
    if (failNext) {
      failNext = false;
      throw Exception('network');
    }
    return const DoubanReviewPage(
      start: 1,
      total: 2,
      items: [DoubanReview(id: '2', title: '第二篇影评')],
    );
  }
}

void main() {
  tearDown(Get.reset);

  test('缺分享地址的影评可用正规影评 ID', () {
    expect(
      const DoubanEntryPage.review(DoubanReview(id: '1222033')).destination,
      Uri.https('m.douban.com', '/movie/review/1222033/'),
    );
  });

  test('影评浮窗的广告资源与评论、登录资源分别处理', () {
    for (final url in [
      'https://at3.doubanio.com/site/kfen/common/lu_h/openjs/e/resource/o.js',
      'https://at4.doubanio.com/mpt/creative',
      'https://pos.baidu.com/bfp/snippetcacher.php',
    ]) {
      expect(isDoubanAdNavigation(Uri.parse(url)), isTrue, reason: url);
    }
    for (final url in [
      'https://m.douban.com/movie/review/17860508/',
      'https://asset.doubanio.com/cuphead/talion-static/app_pages/base.css',
      'https://accounts.douban.com/passport/login',
      'https://sec.douban.com/c',
    ]) {
      expect(isDoubanAdNavigation(Uri.parse(url)), isFalse, reason: url);
    }
  });

  testWidgets('复用预览并在加载失败后重试下一页', (tester) async {
    final service = FakeReviewService();
    final web = DoubanWebFixture();
    WebViewPlatform.instance = web;
    Get.put<MediaDetailService>(service);
    await tester.pumpWidget(
      GetMaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Get.to(
              () => DoubanReviewListPage(key: UniqueKey()),
              binding: BindingsBuilder(
                () => Get.create(() => DoubanReviewListController()),
              ),
              preventDuplicates: false,
              arguments: const DoubanReviewListArgs(
                doubanId: '3001114',
                typeName: '电影',
                title: '沙丘',
                initialItems: [DoubanReview(id: '1', title: '第一篇影评')],
                initialTotal: 2,
              ),
            ),
            child: const Text('查看更多'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('查看更多'));
    await tester.pumpAndSettle();
    expect(find.text('第一篇影评'), findsOneWidget);
    expect(find.byType(DoubanListItem), findsOneWidget);
    expect(service.starts, isEmpty);
    await tester.tap(find.text('第一篇影评'));
    await tester.pumpAndSettle();
    expect(web.visited, [Uri.https('m.douban.com', '/movie/review/1/')]);
    expect(find.text('登录豆瓣'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看更多影评 · 共 2'));
    await tester.pumpAndSettle();
    expect(find.text('第一篇影评'), findsOneWidget);
    expect(service.starts, [1]);
    await tester.tap(find.text('查看更多影评 · 共 2'));
    await tester.pumpAndSettle();
    expect(service.starts, [1, 1]);
    await tester.scrollUntilVisible(find.text('第二篇影评'), 200);
    expect(find.text('第二篇影评'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}
