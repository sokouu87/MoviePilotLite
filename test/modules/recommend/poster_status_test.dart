import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart' hide Response;
import 'package:moviepilot_mobile/applog/app_log.dart';
import 'package:moviepilot_mobile/modules/login/models/login_response.dart';
import 'package:moviepilot_mobile/modules/recommend/controllers/recommend_api_item_ext.dart';
import 'package:moviepilot_mobile/modules/recommend/models/recommend_api_item.dart';
import 'package:moviepilot_mobile/modules/subscribe/controllers/subscribe_service.dart';
import 'package:moviepilot_mobile/modules/subscribe/models/subscribe_lookup.dart';
import 'package:moviepilot_mobile/services/api_client.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/services/media_library_status.dart';
import 'package:moviepilot_mobile/services/server_api_version_service.dart';

class _Api extends GetxService implements ApiClient {
  final calls =
      <
        ({
          String path,
          String? token,
          Map<String, dynamic>? query,
          Completer<Response<dynamic>> reply,
        })
      >[];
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
    final reply = Completer<Response<dynamic>>();
    calls.add((path: path, token: token, query: queryParameters, reply: reply));
    return (await reply.future) as Response<T>;
  }

  void answer(int index, int status, Object? data) {
    calls[index].reply.complete(
      Response<dynamic>(
        requestOptions: RequestOptions(path: calls[index].path),
        statusCode: status,
        data: data,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Session extends GetxService implements AppService {
  @override
  Future<void> onInit() async => super.onInit();
  @override
  final recommendSessionRevision = 0.obs;
  @override
  String get baseUrl => 'https://server-${recommendSessionRevision.value}.test';
  @override
  LoginResponse get loginResponse => LoginResponse(
    accessToken: 'session-${recommendSessionRevision.value}',
    tokenType: 'bearer',
    userId: 1,
    userName: 'test',
    superUser: true,
    level: 1,
    permissions: const {},
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _V3 extends GetxService implements ServerApiVersionService {
  @override
  Future<bool> isV3() async => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  test('入库使用名称、年份和媒体类型，正负结果及请求错误可区分', () async {
    final api = _Api();
    final q = mediaLibraryQuery(
      const RecommendApiItem(
        title: ' ',
        original_name: ' 同名 ',
        title_year: '2026',
        type: '电影',
      ),
      preferTitleYear: true,
    );
    final positive = fetchMediaLibraryStatus(
      api,
      q,
      'test',
      server: 'https://mp.test/path',
    );
    expect(
      api.calls.first.path,
      'https://mp.test/path/api/v1/mediaserver/exists',
    );
    expect(api.calls.first.query, {
      'title': '同名',
      'year': '2026',
      'mtype': '电影',
    });
    expect(api.calls.first.token, 'test');
    api.answer(0, 200, {
      'success': true,
      'data': {
        'item': {'id': 'emby-1'},
      },
    });
    expect(await positive, isTrue);
    final negative = fetchMediaLibraryStatus(api, q, 'test');
    api.answer(1, 200, {'success': true, 'data': {}});
    expect(await negative, isFalse);
    final failure = fetchMediaLibraryStatus(api, q, 'test');
    api.answer(2, 503, null);
    await expectLater(failure, throwsStateError);
  });

  test('MobLand 按 TMDB 标识命中不同名称的入库条目', () async {
    final api = _Api();
    const item = RecommendApiItem(
      title: 'MobLand',
      tmdb_id: '247718',
      year: '2025',
      type: '电视剧',
    );
    final result = fetchPosterLibraryStatus(
      api,
      item.posterLibraryQuery!,
      'test',
      server: 'https://mp.test',
      useV3: true,
      isCurrent: () => true,
    );
    expect(api.calls.single.query, {
      'title': 'MobLand',
      'year': '2025',
      'mtype': '电视剧',
      'media_source': 'themoviedb',
      'media_id': '247718',
    });
    api.answer(0, 200, {
      'success': true,
      'data': {
        'item': {'id': 'emby-1'},
      },
    });
    expect(await result, isTrue);
  });

  test('Doctor X 的豆瓣标识使用服务端已有的 TMDB 关系匹配', () async {
    final api = _Api();
    const item = RecommendApiItem(
      title: 'Doctor X：白色黑手党时代',
      title_year: 'Doctor X：白色黑手党时代 (2026)',
      douban_id: '37235560',
      type: '电视剧',
    );
    final result = fetchPosterLibraryStatus(
      api,
      item.posterLibraryQuery!,
      'test',
      server: 'https://mp.test',
      useV3: true,
      isCurrent: () => true,
    );
    expect(api.calls.single.query, containsPair('year', '2026'));
    api.answer(0, 200, {
      'success': true,
      'data': {'item': {}},
    });
    await flush();
    expect(api.calls[1].path, 'https://mp.test/api/v1/media/mapping');
    expect(api.calls[1].query, {
      'media_source': 'douban',
      'media_id': '37235560',
      'type': 'tv',
    });
    api.answer(1, 200, {
      'success': true,
      'data': {'tmdb_id': 293610, 'tmdb_type': 'tv'},
    });
    await flush();
    expect(api.calls[2].query, {
      'mtype': '电视剧',
      'media_source': 'themoviedb',
      'media_id': '293610',
    });
    api.answer(2, 200, {
      'success': true,
      'data': {
        'item': {'id': 'emby-2'},
      },
    });
    expect(await result, isTrue);
  });

  test('海报入库同键合并、限流、失败可重试、过期重查、旧会话响应丢弃', () async {
    final replies = <Completer<bool>>[];
    var now = DateTime(2026);
    var revision = 1;
    final cache = PosterLibraryStatus((_) {
      final reply = Completer<bool>();
      replies.add(reply);
      return reply.future;
    }, now: () => now);
    Future<bool> lookup(String name) {
      final start = revision;
      return cache.lookup(
        (
          metadata: (title: name, year: '2026', type: '电影'),
          mediaKey: '',
          season: null,
        ),
        start,
        () => revision == start,
      );
    }

    final first = lookup('1');
    expect(identical(first, lookup('1')), isTrue);
    final second = lookup('2');
    final third = lookup('3');
    final fourth = lookup('4');
    expect(replies.length, 3);
    replies[0].complete(true);
    expect(await first, isTrue);
    await flush();
    expect(replies.length, 4);
    expect(await lookup('1'), isTrue);
    replies[1].completeError(StateError('offline'));
    expect(await second, isFalse);
    final retry = lookup('2');
    await flush();
    replies[4].complete(false);
    expect(await retry, isFalse);
    expect(await lookup('2'), isFalse);
    expect(replies.length, 5);
    now = now.add(const Duration(minutes: 4));
    final expired = lookup('1');
    await flush();
    replies[5].complete(false);
    expect(await expired, isFalse);
    revision++;
    final newResult = lookup('3');
    await flush();
    replies[2].complete(true);
    replies[3].complete(true);
    replies[6].complete(false);
    expect(await third, isFalse);
    expect(await fourth, isFalse);
    expect(await newResult, isFalse);
    expect(await lookup('3'), isFalse);
    expect(replies.length, 7);
  });

  test('订阅状态固定服务器与帐号，换号前的回包不会覆盖新帐号', () async {
    final api = Get.put<ApiClient>(_Api()) as _Api;
    final app = Get.put<AppService>(_Session()) as _Session;
    Get.put<AppLog>(AppLog());
    Get.put<ServerApiVersionService>(_V3());
    final service = Get.put(SubscribeService());
    addTearDown(Get.reset);
    final key = subscribeLookup(
      'douban:99',
      season: 2,
      title: '同名',
      mtype: 'tv',
      year: '2026',
    );
    void fetch() => service.prefetchSubscribeStatus(key);
    fetch();
    fetch();
    await flush();
    expect(api.calls.length, 1);
    expect(
      api.calls[0].path,
      'https://server-0.test/api/v1/subscribe/media/99',
    );
    expect(api.calls[0].query, {
      'media_source': 'douban',
      'season': 2,
      'title': '同名',
      'mtype': '电视剧',
      'year': '2026',
    });
    app.recommendSessionRevision.value++;
    fetch();
    await flush();
    expect(api.calls[1].token, 'session-1');
    api.answer(1, 404, null);
    api.answer(0, 200, {'id': 1});
    await flush();
    expect(service.subscribeStatusRx(key).value, isNull);
    fetch();
    await flush();
    expect(api.calls.length, 2);
    app.recommendSessionRevision.value++;
    fetch();
    await flush();
    api.answer(2, 503, null);
    await flush();
    fetch();
    await flush();
    expect(api.calls.length, 4);
    api.answer(3, 200, {'id': 2});
    await flush();
    expect(service.subscribeStatusRx(key).value?.id, 2);
  });

  test('同编号电影、剧集、不同年份各自查询和缓存；海报订阅和详情使用相同身份', () async {
    final api = Get.put<ApiClient>(_Api()) as _Api;
    Get.put<AppService>(_Session());
    Get.put<AppLog>(AppLog());
    Get.put<ServerApiVersionService>(_V3());
    final service = Get.put(SubscribeService());
    addTearDown(Get.reset);
    const poster = RecommendApiItem(
      source: 'tmdb',
      media_id: '16',
      original_name: ' 同名 ',
      title_year: '2026',
      type: 'movie',
      season: 0,
    );
    final film = poster.subscription;
    final tv = poster.copyWith(type: 'tv', season: 1).subscription;
    final remake = poster.copyWith(year: '2025').subscription;
    for (final key in [film, tv, remake, film]) {
      service.prefetchSubscribeStatus(key);
    }
    await flush();
    expect(api.calls.length, 3);
    final common = {'media_source': 'themoviedb', 'title': '同名'};
    expect(api.calls[0].query, {...common, 'mtype': '电影', 'year': '2026'});
    expect(api.calls[1].query, {
      ...common,
      'mtype': '电视剧',
      'year': '2026',
      'season': 1,
    });
    expect(api.calls[2].query, {...common, 'mtype': '电影', 'year': '2025'});
    api.answer(0, 200, {'id': 41});
    api.answer(1, 200, {'id': 41, 'type': '电影'});
    api.answer(2, 404, null);
    await flush();
    final detail = subscribeLookup(
      'themoviedb:16',
      title: '同名',
      mtype: '电影',
      year: '2026',
    );
    expect(detail, film);
    expect(service.subscribeStatusRx(detail).value?.id, 41);
    expect(service.subscribeStatusRx(tv).value, isNull);
    expect(service.subscribeStatusRx(remake).value, isNull);
    final doubanPoster = poster
        .copyWith(source: 'douban', media_id: '42')
        .subscription;
    service.subscribeStatusRx(doubanPoster);
    service.refreshChangedSubscription(film);
    await flush();
    expect(api.calls.length, 5);
    expect(api.calls[3].query?['media_source'], 'themoviedb');
    expect(api.calls[4].query?['media_source'], 'douban');
    api.answer(3, 404, null);
    api.answer(4, 404, null);
    await flush();
    expect(service.subscribeStatusRx(film).value, isNull);
  });
}
