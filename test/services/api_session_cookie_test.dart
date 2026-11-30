import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive_ce/hive.dart';
import 'package:moviepilot_mobile/applog/app_log.dart';
import 'package:moviepilot_mobile/modules/login/models/login_profile.dart';
import 'package:moviepilot_mobile/modules/login/repositories/auth_repository.dart';
import 'package:moviepilot_mobile/modules/profile/controllers/profile_controller.dart';
import 'package:moviepilot_mobile/services/api_client.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/services/hive_service.dart';
import 'package:moviepilot_mobile/services/ios_shared_session_service.dart';
import 'package:moviepilot_mobile/services/server_api_version_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LocalHttpOverrides extends HttpOverrides {}

LoginProfile _profile(String server, int id) => LoginProfile(
  '$server|user$id',
  server,
  'user$id',
  'fixture',
  'fixture-$id',
  'bearer',
  false,
  id,
  'user$id',
  1,
  '{"discovery":true}',
  false,
  DateTime.now(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const switches = [
    (
      name: '同地址账号切换时迟到的全局配置不能写 Cookie',
      changeAddress: false,
      unauthorized: false,
    ),
    (
      name: '更换服务器地址时迟到的全局配置不能写 Cookie',
      changeAddress: true,
      unauthorized: false,
    ),
    (name: '旧账号图片配置的 401 不触发新会话的恢复', changeAddress: false, unauthorized: true),
  ];
  for (final scenario in switches) {
    test(scenario.name, () async {
      final changeAddress = scenario.changeAddress;
      Get.testMode = true;
      SharedPreferences.setMockInitialValues({});
      final directory = await Directory.systemTemp.createTemp('mplite_cookie_');
      final first = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final next = changeAddress
          ? await HttpServer.bind(InternetAddress.loopbackIPv4, 0)
          : first;
      final oldRequested = Completer<void>();
      final releaseOld = Completer<void>();
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
      addTearDown(() async {
        if (!releaseOld.isCompleted) releaseOld.complete();
        await first.close(force: true);
        if (changeAddress) await next.close(force: true);
        Get.reset();
        messenger.setMockMethodCallHandler(channel, null);
        await directory.delete(recursive: true);
      });

      Future<void> respond(HttpRequest request) async {
        final old =
            request.headers.value(HttpHeaders.authorizationHeader) ==
            'Bearer old-token';
        if (old) {
          oldRequested.complete();
          await releaseOld.future;
          if (scenario.unauthorized) {
            request.response.statusCode = HttpStatus.unauthorized;
          }
        }
        request.response.cookies.add(
          Cookie('session', old ? 'old' : 'new')..path = '/',
        );
        request.response.headers.contentType = ContentType.json;
        request.response.write(
          '{"success":false,"data":{"SEARCH_SOURCE":"tmdb","RECOGNIZE_SOURCE":"tmdb","AI_RECOMMEND_ENABLED":false,"USER_UNIQUE_ID":"fixture","SUBSCRIBE_SHARE_MANAGE":false,"WORKFLOW_SHARE_MANAGE":false}}',
        );
        await request.response.close();
      }

      first.listen(respond);
      if (changeAddress) next.listen(respond);

      await HttpOverrides.runWithHttpOverrides(() async {
        Get.put(AppLog());
        final app = Get.put(AppService());
        Get.put(HiveService());
        Get.put(IosSharedSessionService());
        final api = Get.put(ApiClient());
        final auth = Get.put(AuthRepository());
        Get.routing.current = '/main';
        var recoveryAttempts = 0;
        api.setAuthRecoveryHandler(() async {
          recoveryAttempts++;
          return true;
        });
        final oldServer = 'http://127.0.0.1:${first.port}';
        final newServer = 'http://127.0.0.1:${next.port}';
        api.setBaseUrl(oldServer);
        api.setToken('old-token');
        final pending = scenario.unauthorized
            ? api.get<dynamic>('/api/v1/system/env')
            : auth.getUserGlobalConfig(
                server: oldServer,
                accessToken: 'old-token',
              );
        await oldRequested.future.timeout(const Duration(seconds: 2));
        await api.clearSessionCookies();
        api.setBaseUrl(newServer);
        api.setToken('new-token');
        await auth.getUserGlobalConfig(
          server: newServer,
          accessToken: 'new-token',
        );
        expect(app.cookie, 'session=new');

        releaseOld.complete();
        await pending;
        expect(recoveryAttempts, 0);
        expect(app.cookie, 'session=new');
        expect(
          await api.getCookieHeader(url: newServer, preferCache: false),
          'session=new',
        );
      }, _LocalHttpOverrides());
    });
  }

  test('退出清除当前服务器的传输会话，保留账号档案和其他地址 Cookie', () async {
    Get.testMode = true;
    SharedPreferences.setMockInitialValues({});
    final directory = await Directory.systemTemp.createTemp('mplite_logout_');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final requested = Completer<void>();
    final release = Completer<void>();
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => directory.path);
    addTearDown(() async {
      if (!release.isCompleted) release.complete();
      await server.close(force: true);
      Get.reset();
      messenger.setMockMethodCallHandler(channel, null);
      await Hive.close();
      await directory.delete(recursive: true);
    });
    server.listen((request) async {
      final isProbe = request.uri.path.endsWith('/system/global/user');
      if (isProbe) {
        requested.complete();
        await release.future;
      }
      final value = isProbe ? 'late' : request.headers.host!.split(':').first;
      request.response.cookies.add(Cookie('session', value)..path = '/');
      request.response.headers.contentType = ContentType.json;
      request.response.write('{}');
      await request.response.close();
    });
    await HttpOverrides.runWithHttpOverrides(() async {
      Get.put(AppLog());
      final app = Get.put(AppService());
      final hive = await Get.putAsync(() => HiveService().init());
      Get.put(IosSharedSessionService());
      final api = Get.put(ApiClient());
      Get.put(ServerApiVersionService());
      final auth = Get.put(AuthRepository());
      final active = _profile('http://127.0.0.1:${server.port}', 1);
      final other = _profile('http://localhost:${server.port}', 2);
      await hive.loginProfileBox.putAll({active.id: active, other.id: other});
      auth.restoreLocalSession(profile: active);
      await api.get<dynamic>('${active.server}/cookie');
      await api.get<dynamic>('${other.server}/cookie');
      expect(
        await api.getCookieHeader(url: active.server),
        'session=127.0.0.1',
      );
      expect(await api.getCookieHeader(url: other.server), 'session=localhost');
      final pending = auth.getUserGlobalConfig(
        server: active.server,
        accessToken: active.accessToken,
      );
      await requested.future.timeout(const Duration(seconds: 2));
      await ProfileController().logout();
      release.complete();
      await pending;
      expect(api.token, isEmpty);
      expect(app.cookie, isNull);
      expect(await api.getCookieHeader(url: active.server), isNull);
      expect(await api.getCookieHeader(url: other.server), 'session=localhost');
      expect(
        hive.loginProfileBox.values.map((profile) => profile.accessToken),
        unorderedEquals(['fixture-1', 'fixture-2']),
      );
    }, _LocalHttpOverrides());
  });
}
