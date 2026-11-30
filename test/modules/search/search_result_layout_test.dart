import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/applog/app_log.dart';
import 'package:moviepilot_mobile/modules/search/controllers/search_controller.dart';
import 'package:moviepilot_mobile/modules/search/pages/search_media_result_page.dart';
import 'package:moviepilot_mobile/modules/search_result/controllers/search_result_controller.dart';
import 'package:moviepilot_mobile/services/api_client.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Api extends GetxService implements ApiClient {
  @override
  Future<void> onInit() async => super.onInit();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _App extends GetxService implements AppService {
  @override
  Future<void> onInit() async => super.onInit();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Search extends SearchMediaController {
  @override
  Future<void> performSearch() async {}
}

void main() {
  for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
    testWidgets('资源列表紧凑顶栏及易点的排序和筛选 ${theme.brightness}', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 740);
      addTearDown(tester.view.reset);
      addTearDown(Get.reset);
      Get.put<ApiClient>(_Api());
      Get.put<AppService>(_App());
      Get.put(AppLog());
      final search = Get.put<SearchMediaController>(
        _Search()
          ..prefillTitle = '测试片名与很长的附加描述'
          ..sites = [1, 2, 3]
          ..mtype = 'movie',
      );
      await tester.pumpWidget(
        GetMaterialApp(theme: theme, home: const SearchMediaResultPage()),
      );
      await tester.pumpAndSettle();

      expect(find.text('搜索结果'), findsNothing);
      final top = find.byType(AppBar);
      final metadata = ['媒体 测试片名与很长的附加描述', '标题', '站点 3 个', '类型 电影'];
      for (final label in metadata) {
        final chip = find.descendant(of: top, matching: find.text(label));
        expect(chip.hitTestable(), findsOneWidget);
        expect(tester.getCenter(chip).dy, closeTo(tester.getCenter(top).dy, 1));
      }
      final sort = find.byTooltip('排序 · 默认');
      final filter = find.byTooltip('筛选');
      final keyword = find.text('筛选标题、描述、站点…');
      final keywordText = tester.widget<Text>(keyword);
      final field = find
          .ancestor(of: keyword, matching: find.byType(Material))
          .first;
      final foreground = keywordText.style!.color!.computeLuminance();
      final background = tester
          .widget<Material>(field)
          .color!
          .computeLuminance();
      expect(
        foreground > background
            ? (foreground + .05) / (background + .05)
            : (background + .05) / (foreground + .05),
        greaterThanOrEqualTo(4.5),
      );
      expect(tester.getSize(sort), const Size(48, 48));
      expect(tester.getSize(filter), const Size(48, 48));
      expect(tester.getCenter(sort).dx, lessThan(tester.getCenter(keyword).dx));
      expect(
        tester.getCenter(keyword).dx,
        lessThan(tester.getCenter(filter).dx),
      );

      await tester.tapAt(tester.getCenter(sort) + const Offset(-16, 0));
      await tester.pumpAndSettle();
      expect(find.text('排序条件'), findsOneWidget);
      await tester.tap(find.text('正序'));
      await tester.pumpAndSettle();
      expect(search.sortDirection.value, SortDirection.asc);
      await tester.tap(find.text('逆序'));
      await tester.pumpAndSettle();
      expect(search.sortDirection.value, SortDirection.desc);
      await tester.tap(find.text('做种数'));
      await tester.pumpAndSettle();
      expect(search.sortKey.value, SearchResultSortKey.seeders);

      await tester.tapAt(tester.getCenter(filter) + const Offset(16, 0));
      await tester.pumpAndSettle();
      expect(find.text('清空'), findsOneWidget);
      Navigator.of(tester.element(find.text('清空'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(keyword);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '1080p');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(search.keyword.value, '1080p');
      expect(find.text('1080p'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
