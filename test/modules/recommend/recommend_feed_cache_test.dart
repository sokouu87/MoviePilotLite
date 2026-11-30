import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moviepilot_mobile/modules/recommend/models/recommend_api_item.dart';
import 'package:moviepilot_mobile/modules/recommend/models/recommend_feed.dart';
import 'package:moviepilot_mobile/modules/recommend/services/recommend_feed_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _server = 'https://moviepilot.test/Path';
const _douban = RecommendFeedSource.doubanMovies;
const _tmdb = RecommendFeedSource.tmdbMovies;
const _movies = RecommendFeedTab.movies;

FeedPage _page(String title, {bool hasMore = true}) =>
    (items: [RecommendApiItem(title: title, year: '2026')], hasMore: hasMore);

Future<void> _write(
  RecommendFeedCache cache,
  RecommendFeedSource source,
  FeedPage page,
  DateTime at,
) => cache.write(source, page, now: at, isCurrent: () => true);

List<String?> _titles(RecommendFeed feed) =>
    feed.itemsFor(_movies).map((item) => item.title).toList();

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('持久化只保留各源首屏 20 张，按服务器与账号隔离，探测只算综合榜单', () async {
    final cache = RecommendFeedCache(server: _server, userId: 1);
    final now = DateTime.now();
    await _write(cache, RecommendFeedSource.doubanAnimation, _page('动画'), now);
    expect(
      await RecommendFeedCache.hasUsableFirstPage(server: _server, userId: 1),
      isFalse,
    );
    await _write(cache, _douban, (
      items: [
        for (var index = 0; index < 23; index++)
          RecommendApiItem(
            title: '电影 $index',
            season: 2,
            douban_id: '$index',
            overview: '文' * 500,
            poster_path: '/poster.jpg',
            backdrop_path: 'https://example.test/photo?access_token=remove',
            actors: const ['体积大的无关字段'],
            popularity: 99,
          ),
      ],
      hasMore: true,
    ), now);

    final restarted = RecommendFeedCache(server: '$_server/', userId: 1);
    final saved = (await restarted.read(now))[_douban]!;
    expect(saved.isFresh, isTrue);
    expect(saved.page.hasMore, isTrue);
    expect(saved.page.items, hasLength(20));
    final card = saved.page.items[1];
    expect(card.title, '电影 1');
    expect(card.season, 2);
    expect(card.douban_id, '1');
    expect(card.poster_path, '/poster.jpg');
    expect(card.overview?.length, 360);
    expect(card.backdrop_path, isNull);
    expect(card.actors, isEmpty);
    expect(card.popularity, isNull);
    expect(
      await RecommendFeedCache.hasUsableFirstPage(
        server: '$_server/',
        userId: 1,
      ),
      isTrue,
    );
    expect(
      await RecommendFeedCache.hasUsableFirstPage(server: _server, userId: 2),
      isFalse,
    );
    expect(
      await RecommendFeedCache.hasUsableFirstPage(
        server: 'https://moviepilot.test/path',
        userId: 1,
      ),
      isFalse,
    );
  });

  test('新实例首屏从缓存显示，分页正常，从下拉刷新直接请求第一页', () async {
    final now = DateTime(2026, 11, 30);
    final disk = RecommendFeedCache(server: _server, userId: 1);
    await Future.wait([
      _write(disk, _douban, _page('缓存豆瓣'), now),
      _write(disk, _tmdb, _page('缓存 TMDB'), now),
    ]);
    final restarted = RecommendFeedCache(server: _server, userId: 1);
    final calls = <(RecommendFeedSource, int)>[];
    final feed = RecommendFeed(
      now: () => now,
      storageForSession: () => restarted,
      loadPage: (source, page) async {
        calls.add((source, page));
        return _page('${source.name} $page', hasMore: false);
      },
    );
    addTearDown(feed.dispose);

    await feed.ensureLoaded(_movies);
    expect(_titles(feed), ['缓存豆瓣', '缓存 TMDB']);
    expect(calls, isEmpty);
    await feed.loadMore(_movies);
    expect(calls, unorderedEquals([(_douban, 2), (_tmdb, 2)]));
    expect(_titles(feed), [
      '缓存豆瓣',
      '缓存 TMDB',
      'doubanMovies 2',
      'tmdbMovies 2',
    ]);
    calls.clear();
    await feed.refresh(_movies);
    expect(calls, unorderedEquals([(_douban, 1), (_tmdb, 1)]));
    expect(_titles(feed), ['doubanMovies 1', 'tmdbMovies 1']);
  });

  test('超过 30 分钟立即回显，后台请求失败仍保留可见卡片并能重试', () async {
    final now = DateTime(2026, 11, 30);
    final cache = RecommendFeedCache(server: _server, userId: 1);
    await _write(cache, _douban, _page('缓存豆瓣'), now);
    await _write(
      cache,
      _tmdb,
      _page('缓存 TMDB'),
      now.subtract(const Duration(minutes: 31)),
    );
    final started = Completer<void>();
    final request = Completer<FeedPage>();
    final calls = <(RecommendFeedSource, int)>[];
    final feed = RecommendFeed(
      now: () => now,
      storageForSession: () => cache,
      loadPage: (source, page) async {
        calls.add((source, page));
        if (calls.length == 1) {
          started.complete();
          return request.future;
        }
        return _page('后台新卡片', hasMore: false);
      },
    );
    addTearDown(feed.dispose);
    final initial = feed.ensureLoaded(_movies);
    await started.future;
    expect(_titles(feed), ['缓存豆瓣', '缓存 TMDB']);
    expect(feed.loadingFor(_movies), isTrue);
    expect(calls, [(_tmdb, 1)]);
    request.completeError(StateError('暂时离线'));
    await initial;
    expect(_titles(feed), ['缓存豆瓣', '缓存 TMDB']);
    expect(feed.errorFor(_movies), isNotNull);
    expect((await cache.read(now))[_tmdb]?.page.items.single.title, '缓存 TMDB');
    await feed.ensureLoaded(_movies);
    expect(calls, [(_tmdb, 1), (_tmdb, 1)]);
    expect(_titles(feed), ['缓存豆瓣', '后台新卡片']);
    expect(feed.errorFor(_movies), isNull);
  });

  test('7 天、24 月窗口、损坏或版本不兼容缓存都会跳过', () async {
    final now = DateTime.now();
    final cache = RecommendFeedCache(server: _server, userId: 1);
    final cutoff = recommendRecentCutoff(now);
    const yesterday = Duration(days: 1);
    final priorCutoff = cutoff
        .subtract(yesterday)
        .toIso8601String()
        .substring(0, 10);
    await _write(cache, _tmdb, (
      items: [RecommendApiItem(title: '跨过窗口的影片', release_date: priorCutoff)],
      hasMore: true,
    ), now.subtract(yesterday));
    await _write(
      cache,
      _douban,
      _page('七天前榜单'),
      now.subtract(const Duration(days: 7)),
    );
    expect(await cache.read(now), isEmpty);
    expect(
      await RecommendFeedCache.hasUsableFirstPage(server: _server, userId: 1),
      isFalse,
    );

    await _write(cache, _douban, _page('改坏首屏'), now);
    final prefs = await SharedPreferences.getInstance();
    final key = prefs.getKeys().singleWhere(
      (key) => key.endsWith(_douban.apiKey),
    );
    await prefs.setString(
      key,
      prefs.getString(key)!.replaceFirst('"version":1', '"version":2'),
    );
    expect(await cache.read(now), isEmpty);
    await prefs.setString(key, '{损坏的');
    expect(await cache.read(now), isEmpty);
  });

  test('持久化写入阻塞或失败不影响网络首屏，切换账号不写入旧响应', () async {
    final store = _WaitingStorage();
    final oldRequest = Completer<FeedPage>();
    final oldStarted = Completer<void>();
    var switching = false;
    RecommendFeedStorage? active = store;
    final feed = RecommendFeed(
      now: () => DateTime(2026, 11, 30),
      storageForSession: () => active,
      loadPage: (source, page) async {
        if (switching) {
          oldStarted.complete();
          return oldRequest.future;
        }
        return _page('正常首屏');
      },
    );
    addTearDown(feed.dispose);
    const tab = RecommendFeedTab.animation;
    await feed.ensureLoaded(tab);
    expect(feed.itemsFor(tab).single.title, '正常首屏');
    expect(store.pages, ['正常首屏']);
    store.gate.completeError(StateError('无法写入'));

    switching = true;
    final oldLoad = feed.refresh(tab);
    await oldStarted.future;
    active = null;
    feed.sessionChanged();
    oldRequest.complete(_page('旧账号结果'));
    await oldLoad;
    expect(feed.itemsFor(tab), isEmpty);
    expect(store.pages, ['正常首屏']);
  });
}

class _WaitingStorage implements RecommendFeedStorage {
  final gate = Completer<void>();
  final pages = <String?>[];

  @override
  Future<Map<RecommendFeedSource, FeedSnapshot>> read(DateTime now) async =>
      const {};

  @override
  Future<void> write(
    RecommendFeedSource source,
    FeedPage page, {
    required DateTime now,
    required bool Function() isCurrent,
  }) {
    pages.add(page.items.single.title);
    return gate.future;
  }
}
