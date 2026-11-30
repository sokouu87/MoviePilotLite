import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:moviepilot_mobile/app/app_bootstrap.dart';
import 'package:moviepilot_mobile/modules/search/services/app_update_service.dart';
import 'package:moviepilot_mobile/services/hive_service.dart';
import 'package:moviepilot_mobile/services/ios_widget_navigation_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    '小组件冷启动路由和 Hive 同时准备，进入首页后可跳转',
    (tester) async {
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      const widgetChannel = MethodChannel('org.moviepilot/widget_navigation');
      final messenger = tester.binding.defaultBinaryMessenger;
      final directory = Directory.systemTemp.createTempSync(
        'mplite_bootstrap_',
      );
      SharedPreferences.setMockInitialValues({});
      addTearDown(() async {
        Get.reset();
        messenger.setMockMethodCallHandler(pathChannel, null);
        messenger.setMockMethodCallHandler(widgetChannel, null);
        await Hive.close();
        await directory.delete(recursive: true);
      });

      final path = Completer<String>();
      final pendingRouteRequested = Completer<void>();
      messenger.setMockMethodCallHandler(pathChannel, (_) => path.future);
      messenger.setMockMethodCallHandler(widgetChannel, (call) async {
        if (call.method != 'getPendingWidgetRoute') return null;
        pendingRouteRequested.complete();
        return 'moviepilot://system-message';
      });
      await tester.runAsync(() async {
        final booting = bootstrapApp();
        try {
          await pendingRouteRequested.future.timeout(
            const Duration(seconds: 2),
          );
          expect(Get.isRegistered<HiveService>(), isFalse);
        } finally {
          path.complete(directory.path);
          await booting;
        }
        expect(Get.isPrepared<AppUpdateService>(), isTrue);
      });

      await tester.pumpWidget(
        GetMaterialApp(
          initialRoute: '/home',
          getPages: [
            GetPage(name: '/home', page: () => const Scaffold()),
            GetPage(
              name: '/system-message',
              page: () => const Scaffold(body: Text('消息列表')),
            ),
          ],
        ),
      );
      Get.find<IosWidgetNavigationService>().navigateToPendingRoute();
      await tester.pumpAndSettle();
      expect(find.text('消息列表'), findsOneWidget);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );
}
