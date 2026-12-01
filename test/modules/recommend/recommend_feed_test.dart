import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:moviepilot_mobile/modules/recommend/models/recommend_api_item.dart';
import 'package:moviepilot_mobile/modules/recommend/models/recommend_feed.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _movies = RecommendFeedTab.movies;
const _series = RecommendFeedTab.series;
const _combined = RecommendFeedTab.combined;
const _doubanMovies = RecommendFeedSource.doubanMovies;
const _doubanGlobal = RecommendFeedSource.doubanGlobal;
const _tmdbMovies = RecommendFeedSource.tmdbMovies;
const _tmdbSeries = RecommendFeedSource.tmdbSeries;

RecommendFeed _feed(FeedPageLoader loader, {DateTime? today}) {
  final feed = RecommendFeed(
    loadPage: loader,
    now: () => today ?? DateTime(2026, 11, 30),
  );
  addTearDown(feed.dispose);
  return feed;
}

FeedPage _page(List<RecommendApiItem> items, {bool hasMore = false}) =>
    (items: items, hasMore: hasMore);

List<String?> _titles(RecommendFeed feed, RecommendFeedTab tab) =>
    feed.itemsFor(tab).map((item) => item.title).toList();

void main() {
  test('设备重启后恢复筛选和跨来源隐藏，同榜同名不同编号的作品保留', () async {
    SharedPreferences.setMockInitialValues({});
    const hidden = RecommendApiItem(
      title: '同名剧集',
      year: '2026',
      type: '电视剧',
      douban_id: '101',
    );
    final other = hidden.copyWith(douban_id: '102');
    final alias = hidden.copyWith(douban_id: null, tmdb_id: '201');
    RecommendFeed open() {
      final feed = RecommendFeed(
        now: () => DateTime(2026, 11),
        browsePreferenceKey: () => 'browse-test',
        loadPage: (source, page) async => switch (source) {
          RecommendFeedSource.doubanDomestic => _page([hidden, other]),
          _tmdbSeries => _page([alias]),
          _ => _page([]),
        },
      );
      addTearDown(feed.dispose);
      return feed;
    }

    final first = open();
    await first.ensureLoaded(RecommendFeedTab.domestic);
    expect(first.browseFilter, defaultRecommendBrowseFilter);
    expect(await first.hide(RecommendFeedTab.domestic, hidden), isTrue);
    expect(first.itemsFor(RecommendFeedTab.domestic), [other]);
    const filter = (
      hideLibrary: true,
      hideSubscribed: true,
      minimumRating: 7.5,
    );
    expect(await first.setBrowseFilter(filter), isTrue);

    final reopened = open();
    await reopened.ensureLoaded(_series);
    expect(reopened.browseFilter, filter);
    expect(reopened.itemsFor(_series), isEmpty);
    await reopened.ensureLoaded(RecommendFeedTab.domestic);
    expect(reopened.itemsFor(RecommendFeedTab.domestic), [other]);
  });

  test('综合和类型页按榜单顺序交织，并共享并发请求和已缓存的页', () async {
    final calls = <(RecommendFeedSource, int)>[];
    final gate = Completer<void>();
    final feed = _feed((source, page) async {
      calls.add((source, page));
      await gate.future;
      final rank = '${source.name} $page';
      return _page([
        RecommendApiItem(title: '$rank-1', year: '2026'),
        if (source != _doubanGlobal)
          RecommendApiItem(title: '$rank-2', year: '2026'),
      ], hasMore: page == 1 && source != _doubanGlobal);
    });

    final loadCombined = feed.ensureLoaded(_combined);
    final loadMovies = feed.ensureLoaded(_movies);
    expect(feed.loadingFor(_combined), isTrue);
    expect(feed.loadingFor(_movies), isTrue);
    gate.complete();
    await Future.wait([loadCombined, loadMovies]);

    expect(
      calls,
      unorderedEquals([
        (_doubanMovies, 1),
        (_doubanGlobal, 1),
        (_tmdbMovies, 1),
        (_tmdbSeries, 1),
      ]),
    );
    final first = _titles(feed, _combined);
    expect(first, [
      'doubanMovies 1-1',
      'doubanGlobal 1-1',
      'tmdbMovies 1-1',
      'tmdbSeries 1-1',
      'doubanMovies 1-2',
      'tmdbMovies 1-2',
      'tmdbSeries 1-2',
    ]);
    expect(_titles(feed, _movies), [
      'doubanMovies 1-1',
      'tmdbMovies 1-1',
      'doubanMovies 1-2',
      'tmdbMovies 1-2',
    ]);

    calls.clear();
    await feed.loadMore(_movies);
    await feed.loadMore(_combined);
    await feed.ensureLoaded(_series);
    expect(
      calls,
      unorderedEquals([(_doubanMovies, 2), (_tmdbMovies, 2), (_tmdbSeries, 2)]),
    );
    expect(_titles(feed, _combined), [
      ...first,
      'doubanMovies 2-1',
      'tmdbMovies 2-1',
      'tmdbSeries 2-1',
      'doubanMovies 2-2',
      'tmdbMovies 2-2',
      'tmdbSeries 2-2',
    ]);
    expect(_titles(feed, _series), [
      'doubanGlobal 1-1',
      'tmdbSeries 1-1',
      'tmdbSeries 1-2',
    ]);
    expect(feed.hasMoreFor(_combined), isFalse);
    expect(feed.hasMoreFor(_series), isTrue);
    expect(feed.loadingFor(_combined), isFalse);
  });

  test('动漫和国产剧各只加载对应榜单', () async {
    final calls = <(RecommendFeedSource, int)>[];
    final feed = _feed((source, page) async {
      calls.add((source, page));
      return _page([RecommendApiItem(title: source.name)]);
    });
    await feed.ensureLoaded(RecommendFeedTab.animation);
    await feed.ensureLoaded(RecommendFeedTab.domestic);
    expect(calls, [
      (RecommendFeedSource.doubanAnimation, 1),
      (RecommendFeedSource.doubanDomestic, 1),
    ]);
    expect(_titles(feed, RecommendFeedTab.animation), ['doubanAnimation']);
    expect(_titles(feed, RecommendFeedTab.domestic), ['doubanDomestic']);
  });

  test('仅 TMDB 按 24 个日历月筛首映和首播日期，独立年份保守回退', () async {
    final feed = _feed(
      (source, page) async => switch (source) {
        _doubanMovies => _page([
          const RecommendApiItem(title: '豆瓣旧片', release_date: '1980-01-01'),
          const RecommendApiItem(title: '豆瓣无日期'),
        ]),
        _tmdbMovies => _page([
          const RecommendApiItem(title: '边界之前', release_date: '2024-11-29'),
          const RecommendApiItem(title: '在边界日', release_date: '2024-11-30'),
          const RecommendApiItem(title: '今天首映', release_date: '2026-11-30'),
          const RecommendApiItem(title: '明天首映', release_date: '2026-12-01'),
          const RecommendApiItem(title: '最近年份', year: '2025'),
          const RecommendApiItem(title: '边界年份', year: '2024'),
          const RecommendApiItem(title: '未来年份', year: '2027'),
          const RecommendApiItem(title: '无日期', title_year: '无日期 (2026)'),
          const RecommendApiItem(title: '格式不完整', release_date: '2026'),
          const RecommendApiItem(title: '无效日期', release_date: '2026-02-30'),
        ]),
        _tmdbSeries => _page([
          const RecommendApiItem(
            title: '长寿电视剧',
            first_air_date: '2011-01-02',
            last_air_date: '2026-11-20',
            year: '2026',
          ),
          const RecommendApiItem(title: '本季首播', first_air_date: '2026-10-01'),
          const RecommendApiItem(title: '无首播日期', last_air_date: '2026-11-29'),
          const RecommendApiItem(title: '生产接口首播', release_date: '2026-11-28'),
        ]),
        _ => _page([]),
      },
    );
    await feed.ensureLoaded(_combined);
    expect(_titles(feed, _combined), [
      '豆瓣旧片',
      '在边界日',
      '本季首播',
      '豆瓣无日期',
      '今天首映',
      '生产接口首播',
      '最近年份',
    ]);
  });

  test('闰日向前推两年时把截止日收敛到 2 月最后一天', () async {
    expect(recommendRecentCutoff(DateTime(2028, 2, 29)), DateTime(2026, 2, 28));
    final feed = _feed(
      (source, page) async => switch (source) {
        _tmdbMovies => _page([
          const RecommendApiItem(title: '前一天', release_date: '2026-02-27'),
          const RecommendApiItem(title: '两年前', release_date: '2026-02-28'),
        ]),
        _ => _page([]),
      },
      today: DateTime(2028, 2, 29),
    );
    await feed.ensureLoaded(_movies);
    expect(_titles(feed, _movies), ['两年前']);
  });

  test('跨源和跨页按类型与 ID 命名空间去重，并保留同名翻拍和不同剧种', () async {
    final feed = _feed(
      (source, page) async => switch ((source, page)) {
        (_doubanMovies, 1) => _page([
          const RecommendApiItem(title: '海岛', tmdb_id: '11'),
          const RecommendApiItem(title: '同名  作品', year: '2025', douban_id: '2'),
          const RecommendApiItem(title: '翻拍', year: '1980', douban_id: '3'),
          const RecommendApiItem(title: '异站同号', douban_id: '4'),
          const RecommendApiItem(title: '同年不同作品', year: '2025', tmdb_id: '5'),
        ], hasMore: true),
        (_doubanMovies, 2) => _page([
          const RecommendApiItem(title: '同作品的别名', tmdb_id: '11'),
          const RecommendApiItem(title: '已匹配作品的别名', imdb_id: 'tt22'),
          const RecommendApiItem(title: '新增豆瓣电影', douban_id: '8'),
        ]),
        (_tmdbMovies, 1) => _page([
          const RecommendApiItem(
            title: '海岛别名',
            year: '2025',
            media_id: 'tmdb:11',
          ),
          const RecommendApiItem(
            title: ' 同名 作品 ',
            year: '2025',
            media_id: '22',
            source: 'TMDB',
            imdb_id: 'tt22',
          ),
          const RecommendApiItem(title: '翻拍', year: '2025', tmdb_id: '6'),
          const RecommendApiItem(title: '另一部电影', year: '2025', tmdb_id: '4'),
          const RecommendApiItem(title: '同年不同作品', year: '2025', tmdb_id: '7'),
        ], hasMore: true),
        (_tmdbMovies, 2) => _page([
          const RecommendApiItem(title: '另一个海岛名称', year: '2025', tmdb_id: '11'),
        ]),
        (_tmdbSeries, 1) => _page([
          const RecommendApiItem(title: '海岛', year: '2025', tmdb_id: '11'),
        ]),
        _ => _page([]),
      },
    );
    await feed.ensureLoaded(_combined);
    final first = _titles(feed, _combined);
    expect(first, [
      '海岛',
      '海岛',
      '同名  作品',
      '翻拍',
      '翻拍',
      '异站同号',
      '另一部电影',
      '同年不同作品',
      '同年不同作品',
    ]);
    await feed.loadMore(_combined);
    expect(_titles(feed, _combined), [...first, '新增豆瓣电影']);
  });

  test('过滤后连续空页有上限，继续翻页从上次页码取有效内容', () async {
    final seen = <int>[];
    final feed = _feed((source, page) async {
      if (source != _tmdbMovies) return _page([]);
      seen.add(page);
      if (page < 4) {
        return _page([
          RecommendApiItem(title: '过期电影 $page', year: '1990'),
        ], hasMore: true);
      }
      return _page([const RecommendApiItem(title: '新片', year: '2026')]);
    });
    await feed.ensureLoaded(_movies);
    expect(seen, [1, 2, 3]);
    expect(feed.itemsFor(_movies), isEmpty);
    expect(feed.hasMoreFor(_movies), isTrue);
    await feed.loadMore(_movies);
    expect(seen, [1, 2, 3, 4]);
    expect(_titles(feed, _movies), ['新片']);
    expect(feed.hasMoreFor(_movies), isFalse);
  });

  test('分页部分失败时保留成功结果，失败页可重试且健康来源继续翻页', () async {
    final calls = <(RecommendFeedSource, int)>[];
    var tmdbFailed = true;
    final feed = _feed((source, page) {
      calls.add((source, page));
      if (source == _tmdbMovies && page == 2 && tmdbFailed) {
        throw StateError('请求失败');
      }
      return Future.value(
        _page([
          RecommendApiItem(title: '${source.name} $page', year: '2025'),
        ], hasMore: source == _doubanMovies ? page < 3 : page < 2),
      );
    });

    await feed.ensureLoaded(_movies);
    await feed.loadMore(_movies);
    expect(_titles(feed, _movies), [
      'doubanMovies 1',
      'tmdbMovies 1',
      'doubanMovies 2',
    ]);
    expect(feed.hasMoreFor(_movies), isTrue);
    expect(feed.errorFor(_movies), '部分榜单加载失败，请重试');
    tmdbFailed = false;
    calls.clear();
    await feed.loadMore(_movies);
    expect(calls, unorderedEquals([(_doubanMovies, 3), (_tmdbMovies, 2)]));
    expect(_titles(feed, _movies), [
      'doubanMovies 1',
      'tmdbMovies 1',
      'doubanMovies 2',
      'doubanMovies 3',
      'tmdbMovies 2',
    ]);
    expect(feed.errorFor(_movies), isNull);
    expect(feed.hasMoreFor(_movies), isFalse);
  });

  test('手动刷新重取首屏并共享新缓存，失败时保留对应来源旧内容', () async {
    var generation = 1;
    var doubanFailed = false;
    final calls = <(RecommendFeedSource, int)>[];
    final feed = _feed((source, page) async {
      calls.add((source, page));
      if (source == _doubanMovies && doubanFailed) throw StateError('请求失败');
      return _page([
        RecommendApiItem(
          title: '${source.name} $generation-$page',
          year: '2025',
        ),
      ]);
    });
    await feed.ensureLoaded(_movies);
    generation++;
    doubanFailed = true;
    calls.clear();
    await feed.refresh(_movies);
    expect(calls, unorderedEquals([(_doubanMovies, 1), (_tmdbMovies, 1)]));
    expect(_titles(feed, _movies), ['doubanMovies 1-1', 'tmdbMovies 2-1']);
    expect(feed.errorFor(_movies), '部分榜单加载失败，请重试');

    calls.clear();
    doubanFailed = false;
    await feed.ensureLoaded(_combined);
    expect(
      calls,
      unorderedEquals([
        (_doubanMovies, 1),
        (_doubanGlobal, 1),
        (_tmdbSeries, 1),
      ]),
    );
    expect(_titles(feed, _combined), [
      'doubanMovies 2-1',
      'doubanGlobal 2-1',
      'tmdbMovies 2-1',
      'tmdbSeries 2-1',
    ]);
    await feed.loadMore(_movies);
    expect(_titles(feed, _movies), ['tmdbMovies 2-1', 'doubanMovies 2-1']);
    expect(feed.errorFor(_movies), isNull);
  });

  test('刷新期间同标签共享操作，较慢的旧首屏不能覆盖刷新的结果', () async {
    final started = Completer<void>();
    final oldResult = Completer<FeedPage>();
    final source = RecommendFeedSource.doubanDomestic;
    const tab = RecommendFeedTab.domestic;
    final calls = <(RecommendFeedSource, int)>[];
    final feed = _feed((source, page) async {
      calls.add((source, page));
      if (calls.length == 1) {
        started.complete();
        return oldResult.future;
      }
      return _page([const RecommendApiItem(title: '新首屏')]);
    });
    final previous = feed.ensureLoaded(tab);
    await started.future;
    final refreshing = feed.refresh(tab);
    final refreshAgain = feed.refresh(tab);
    expect(identical(refreshing, refreshAgain), isTrue);
    await refreshing;
    expect(_titles(feed, tab), ['新首屏']);

    oldResult.complete(_page([const RecommendApiItem(title: '旧首屏')]));
    await previous;
    expect(_titles(feed, tab), ['新首屏']);
    expect(calls, [(source, 1), (source, 1)]);
    expect(feed.loadingFor(tab), isFalse);
  });

  test('所有源首屏失败后再次打开同一标签可重试', () async {
    var fail = true;
    final feed = _feed((source, page) async {
      if (fail) throw StateError('请求失败');
      return _page([RecommendApiItem(title: source.name, year: '2025')]);
    });
    await feed.ensureLoaded(_movies);
    expect(feed.itemsFor(_movies), isEmpty);
    expect(feed.errorFor(_movies), '榜单加载失败，请重试');
    fail = false;
    await feed.ensureLoaded(_movies);
    expect(_titles(feed, _movies), ['doubanMovies', 'tmdbMovies']);
    expect(feed.errorFor(_movies), isNull);
  });

  test('同一来源返回相同顺序的整页时停止该来源，其他来源继续分页', () async {
    final calls = <(RecommendFeedSource, int)>[];
    final feed = _feed((source, page) async {
      calls.add((source, page));
      if (source == _doubanMovies) {
        return _page([
          RecommendApiItem(title: '同 ID 的影片 $page', douban_id: '1'),
          const RecommendApiItem(title: '同一页的另一影片', douban_id: '2'),
        ], hasMore: true);
      }
      return _page([
        RecommendApiItem(title: '新片 $page', year: '2026', tmdb_id: '$page'),
      ], hasMore: page < 3);
    });
    await feed.ensureLoaded(_movies);
    await feed.loadMore(_movies);
    await feed.loadMore(_movies);
    expect(
      calls,
      unorderedEquals([
        (_doubanMovies, 1),
        (_tmdbMovies, 1),
        (_doubanMovies, 2),
        (_tmdbMovies, 2),
        (_tmdbMovies, 3),
      ]),
    );
    expect(feed.hasMoreFor(_movies), isFalse);
    expect(_titles(feed, _movies), [
      '同 ID 的影片 1',
      '新片 1',
      '同一页的另一影片',
      '新片 2',
      '新片 3',
    ]);
  });
}
