import 'package:flutter/foundation.dart';
import 'package:moviepilot_mobile/modules/recommend/models/recommend_api_item.dart';
import 'package:moviepilot_mobile/utils/media_identity_util.dart';

enum RecommendFeedSource {
  doubanMovies('douban', true, 'douban_movie_hot'),
  doubanGlobal('douban', false, 'douban_tv_weekly_global'),
  tmdbMovies('themoviedb', true, 'tmdb_movies'),
  tmdbSeries('themoviedb', false, 'tmdb_tvs'),
  doubanAnimation('douban', false, 'douban_tv_animation'),
  doubanDomestic('douban', false, 'douban_tv_weekly_chinese');

  const RecommendFeedSource(this.catalog, this.isMovie, this.apiKey);

  final String catalog;
  final bool isMovie;
  final String apiKey;
}

enum RecommendFeedTab {
  combined('综合', [
    RecommendFeedSource.doubanMovies,
    RecommendFeedSource.doubanGlobal,
    RecommendFeedSource.tmdbMovies,
    RecommendFeedSource.tmdbSeries,
  ]),
  movies('热门电影', [
    RecommendFeedSource.doubanMovies,
    RecommendFeedSource.tmdbMovies,
  ]),
  series('热门电视剧', [
    RecommendFeedSource.doubanGlobal,
    RecommendFeedSource.tmdbSeries,
  ]),
  animation('豆瓣热门动漫', [RecommendFeedSource.doubanAnimation]),
  domestic('国产剧集榜', [RecommendFeedSource.doubanDomestic]);

  const RecommendFeedTab(this.label, this._sources);

  final String label;
  final List<RecommendFeedSource> _sources;
}

typedef FeedPage = ({List<RecommendApiItem> items, bool hasMore});
typedef FeedPageLoader =
    Future<FeedPage> Function(RecommendFeedSource source, int page);

typedef _FeedEntry = (RecommendFeedSource, RecommendApiItem);
typedef _SourceBatch = ({
  RecommendFeedSource source,
  List<RecommendApiItem> items,
  int nextPage,
  bool hasMore,
  bool failed,
});

class RecommendFeed extends ChangeNotifier {
  RecommendFeed({required FeedPageLoader loadPage, DateTime Function()? now})
    : _loadPage = loadPage,
      _now = now ?? DateTime.now;

  // 空页也要推进页码，单次操作最多连续跨过三页。
  static const _emptyPageLimit = 3;

  final FeedPageLoader _loadPage;
  final DateTime Function() _now;
  final _tabs = <RecommendFeedTab, _TabState>{};
  final _latestCaches = <RecommendFeedSource, _SourceCache>{};
  bool _disposed = false;

  List<RecommendApiItem> itemsFor(RecommendFeedTab tab) =>
      _tabs[tab]?.items ?? const [];

  bool loadingFor(RecommendFeedTab tab) => _tabs[tab]?.operation != null;

  bool hasMoreFor(RecommendFeedTab tab) =>
      _tabs[tab]?.sources.values.any((source) => source.hasMore) ?? true;

  String? errorFor(RecommendFeedTab tab) {
    final sources = _tabs[tab]?.sources.values;
    final failed = sources?.where((source) => source.failed).length ?? 0;
    if (failed == 0) return null;
    return failed == tab._sources.length ? '榜单加载失败，请重试' : '部分榜单加载失败，请重试';
  }

  Future<void> ensureLoaded(RecommendFeedTab tab) => _run(tab, initial: true);

  Future<void> refresh(RecommendFeedTab tab) => _run(tab, refresh: true);

  Future<void> loadMore(RecommendFeedTab tab) => _run(tab);

  Future<void> _run(
    RecommendFeedTab tab, {
    bool initial = false,
    bool refresh = false,
  }) {
    if (_disposed) return Future.value();
    final state = _tabs.putIfAbsent(
      tab,
      () => _TabState({
        for (final source in tab._sources)
          source: _SourceState(
            _latestCaches.putIfAbsent(source, _SourceCache.new),
          ),
      }),
    );
    final pending = state.operation;
    if (pending != null && (!refresh || state.refreshing)) return pending;

    final sources = <RecommendFeedSource, _SourceState>{};
    for (final entry in state.sources.entries) {
      final source = entry.key;
      final progress = entry.value;
      if (refresh) {
        final cache = _latestCaches[source] = _SourceCache();
        sources[source] = _SourceState(cache, replacing: true);
      } else if (progress.hasMore &&
          (!initial || progress.nextPage == 1 || progress.failed)) {
        sources[source] = progress;
      }
    }
    if (sources.isEmpty) return Future.value();

    late final Future<void> operation;
    bool isCurrent() => !_disposed && identical(state.operation, operation);
    operation =
        Future<void>.microtask(() async {
          if (!isCurrent()) return;
          final today = _now();
          final batches = await Future.wait([
            for (final entry in sources.entries)
              _read(entry.key, entry.value, today, isCurrent),
          ]);
          if (!isCurrent()) return;
          _apply(state, sources, batches, refresh: refresh);
        }).whenComplete(() {
          if (!isCurrent()) return;
          state.operation = null;
          state.refreshing = false;
          notifyListeners();
        });
    state.operation = operation;
    state.refreshing = refresh;
    notifyListeners();
    return operation;
  }

  Future<_SourceBatch> _read(
    RecommendFeedSource source,
    _SourceState progress,
    DateTime today,
    bool Function() isCurrent,
  ) async {
    var nextPage = progress.nextPage;
    var hasMore = true;
    var items = const <RecommendApiItem>[];
    var failed = false;
    for (var read = 0; read < _emptyPageLimit && hasMore; read++) {
      if (!isCurrent()) break;
      try {
        final page = await progress.cache.read(source, nextPage, _loadPage);
        nextPage++;
        hasMore = page.hasMore;
        items = source.catalog == 'themoviedb'
            ? page.items
                  .where((item) => _withinWindow(source, item, today))
                  .toList()
            : page.items;
        if (items.isNotEmpty) break;
      } catch (_) {
        failed = true;
        break;
      }
    }
    return (
      source: source,
      items: items,
      nextPage: nextPage,
      hasMore: hasMore,
      failed: failed,
    );
  }

  void _apply(
    _TabState state,
    Map<RecommendFeedSource, _SourceState> sources,
    List<_SourceBatch> batches, {
    required bool refresh,
  }) {
    final replacements = <RecommendFeedSource>{};
    final incoming = <RecommendFeedSource, List<RecommendApiItem>>{};
    for (final batch in batches) {
      final source = batch.source;
      final progress = sources[source]!;
      state.sources[source] = progress
        ..nextPage = batch.nextPage
        ..hasMore = batch.hasMore
        ..failed = batch.failed;
      if (batch.failed ||
          (progress.replacing && batch.items.isEmpty && batch.hasMore)) {
        if (refresh) {
          incoming[source] = [
            for (final (previousSource, item) in state.entries)
              if (previousSource == source) item,
          ];
        }
        continue;
      }
      if (progress.replacing) {
        replacements.add(source);
        progress.replacing = false;
      }
      incoming[source] = batch.items;
    }
    if (refresh && replacements.isEmpty) return;
    state.entries = [
      if (!refresh)
        for (final entry in state.entries)
          if (!replacements.contains(entry.$1)) entry,
      ..._interleave(incoming),
    ];
    state.items = List.unmodifiable(_uniqueItems(state.entries));
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _TabState {
  _TabState(this.sources);

  final Map<RecommendFeedSource, _SourceState> sources;
  List<_FeedEntry> entries = const [];
  List<RecommendApiItem> items = const [];
  Future<void>? operation;
  bool refreshing = false;
}

class _SourceState {
  _SourceState(this.cache, {this.replacing = false});

  final _SourceCache cache;
  int nextPage = 1;
  bool hasMore = true;
  bool failed = false;
  bool replacing;
}

class _SourceCache {
  // 标签页各自推进页码，复用同一代榜单已缓存或正在请求的页。
  final _pages = <int, Future<FeedPage>>{};

  Future<FeedPage> read(
    RecommendFeedSource source,
    int page,
    FeedPageLoader loadPage,
  ) {
    return _pages.putIfAbsent(page, () async {
      try {
        return await Future<FeedPage>.sync(() => loadPage(source, page));
      } catch (_) {
        _pages.remove(page);
        rethrow;
      }
    });
  }
}

Iterable<_FeedEntry> _interleave(
  Map<RecommendFeedSource, List<RecommendApiItem>> items,
) sync* {
  var rank = 0;
  while (true) {
    var added = false;
    for (final entry in items.entries) {
      if (rank < entry.value.length) {
        yield (entry.key, entry.value[rank]);
        added = true;
      }
    }
    if (!added) return;
    rank++;
  }
}

final _fullDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final _fullYear = RegExp(r'^\d{4}$');
final _spaces = RegExp(r'\s+');

String _mediaType(RecommendFeedSource source, RecommendApiItem item) =>
    switch (item.type?.trim().toLowerCase()) {
      '电影' || 'movie' => 'movie',
      '电视剧' || 'tv' => 'tv',
      _ => source.isMovie ? 'movie' : 'tv',
    };

DateTime? _premiere(RecommendFeedSource source, RecommendApiItem item) =>
    _mediaType(source, item) == 'movie'
    ? _parseDate(item.release_date)
    : _parseDate(item.first_air_date) ?? _parseDate(item.release_date);

DateTime? _parseDate(String? value) {
  final raw = value?.trim();
  if (raw == null || !_fullDate.hasMatch(raw)) return null;
  final parsed = DateTime.tryParse(raw);
  // DateTime 允许超出月份天数并进位，榜单日期需要按原值校验。
  if (parsed == null ||
      parsed.month != int.parse(raw.substring(5, 7)) ||
      parsed.day != int.parse(raw.substring(8, 10))) {
    return null;
  }
  return parsed;
}

int? _year(RecommendApiItem item) {
  final raw = item.year?.trim();
  return raw != null && _fullYear.hasMatch(raw) ? int.parse(raw) : null;
}

bool _withinWindow(
  RecommendFeedSource source,
  RecommendApiItem item,
  DateTime today,
) {
  final cutoff = recommendRecentCutoff(today);
  final premiere = _premiere(source, item);
  if (premiere == null) {
    final year = _year(item);
    return year != null && year > cutoff.year && year <= today.year;
  }
  return !premiere.isBefore(cutoff) &&
      !premiere.isAfter(DateTime(today.year, today.month, today.day));
}

DateTime recommendRecentCutoff(DateTime today) {
  final cutoffYear = today.year - 2;
  final lastDay = DateTime(cutoffYear, today.month + 1, 0).day;
  final cutoffDay = today.day > lastDay ? lastDay : today.day;
  return DateTime(cutoffYear, today.month, cutoffDay);
}

typedef _StrongKey = (String type, String namespace, String id);
typedef _TitleKey = (String type, String title, int year);

class _SeenTitle {
  final catalogs = <String>{};
  final namespaces = <String>{};
}

Iterable<RecommendApiItem> _uniqueItems(List<_FeedEntry> entries) sync* {
  final byId = <_StrongKey, _SeenTitle>{};
  final byTitle = <_TitleKey, Set<_SeenTitle>>{};
  for (final (source, item) in entries) {
    final type = _mediaType(source, item);
    final ids = _strongKeys(source, item, type);
    final title =
        [item.title, item.original_title, item.original_name, item.en_title]
            .whereType<String>()
            .map((name) => name.trim())
            .firstWhere((name) => name.isNotEmpty, orElse: () => '');
    final year = _premiere(source, item)?.year ?? _year(item);
    final titleKey = title.isEmpty || year == null
        ? null
        : (type, title.toLowerCase().replaceAll(_spaces, ' '), year);
    var seen = ids.map((id) => byId[id]).whereType<_SeenTitle>().firstOrNull;
    if (seen == null && titleKey != null) {
      final candidates = byTitle[titleKey]?.where(
        (match) =>
            !match.catalogs.contains(source.catalog) &&
            !ids.any((id) => match.namespaces.contains(id.$2)),
      );
      if (candidates != null && candidates.length == 1) {
        seen = candidates.single;
      }
    }
    final isNew = seen == null;
    final group = seen ?? _SeenTitle();
    group.catalogs.add(source.catalog);
    for (final id in ids) {
      group.namespaces.add(id.$2);
      byId.putIfAbsent(id, () => group);
    }
    if (titleKey != null) {
      byTitle.putIfAbsent(titleKey, () => {}).add(group);
    }
    if (isNew) yield item;
  }
}

Set<_StrongKey> _strongKeys(
  RecommendFeedSource source,
  RecommendApiItem item,
  String type,
) {
  final namespace =
      normalizeMediaSource(item.source) ??
      normalizeMediaSource(item.mediaid_prefix) ??
      source.catalog;
  final identities = [
    MediaIdentity.parse(item.media_id) ??
        MediaIdentity.parse('$namespace:${item.media_id ?? ''}'),
    MediaIdentity.parse('tmdb:${item.tmdb_id ?? ''}'),
    MediaIdentity.parse('douban:${item.douban_id ?? ''}'),
    MediaIdentity.parse('imdb:${item.imdb_id ?? ''}'),
    MediaIdentity.parse('tvdb:${item.tvdb_id ?? ''}'),
    MediaIdentity.parse('bangumi:${item.bangumi_id ?? ''}'),
  ];
  return {for (final id in identities.nonNulls) (type, id.source, id.id)};
}
