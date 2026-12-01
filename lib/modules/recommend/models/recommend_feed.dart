import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:moviepilot_mobile/modules/recommend/models/recommend_api_item.dart';
import 'package:moviepilot_mobile/utils/media_identity_util.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  movies('电影', [
    RecommendFeedSource.doubanMovies,
    RecommendFeedSource.tmdbMovies,
  ]),
  series('电视剧', [
    RecommendFeedSource.doubanGlobal,
    RecommendFeedSource.tmdbSeries,
  ]),
  animation('动漫', [RecommendFeedSource.doubanAnimation]),
  domestic('国产', [RecommendFeedSource.doubanDomestic]);

  const RecommendFeedTab(this.label, this.sources);

  final String label;
  final List<RecommendFeedSource> sources;
}

typedef FeedPage = ({List<RecommendApiItem> items, bool hasMore});
typedef FeedPageLoader =
    Future<FeedPage> Function(RecommendFeedSource source, int page);
typedef FeedSnapshot = ({FeedPage page, bool isFresh});
typedef RecommendBrowseFilter = ({
  bool hideLibrary,
  bool hideSubscribed,
  double minimumRating,
});

const defaultRecommendBrowseFilter = (
  hideLibrary: false,
  hideSubscribed: false,
  minimumRating: 0.0,
);

abstract interface class RecommendFeedStorage {
  Future<Map<RecommendFeedSource, FeedSnapshot>> read(DateTime now);

  Future<void> write(
    RecommendFeedSource source,
    FeedPage page, {
    required DateTime now,
    required bool Function() isCurrent,
  });
}

typedef _FeedEntry = (RecommendFeedSource, RecommendApiItem);
typedef _SourceBatch = ({
  RecommendFeedSource source,
  List<RecommendApiItem> items,
  int nextPage,
  bool hasMore,
  bool failed,
});

class RecommendFeed extends ChangeNotifier {
  RecommendFeed({
    required FeedPageLoader loadPage,
    DateTime Function()? now,
    RecommendFeedStorage? Function()? storageForSession,
    String? Function()? browsePreferenceKey,
  }) : _loadPage = loadPage,
       _storageForSession = storageForSession,
       _browsePreferenceKey = browsePreferenceKey,
       _now = now ?? DateTime.now;

  // 空页也要推进页码，单次操作最多连续跨过三页。
  static const _emptyPageLimit = 3;
  static const _cacheReadLimit = Duration(milliseconds: 150);

  final FeedPageLoader _loadPage;
  final DateTime Function() _now;
  final RecommendFeedStorage? Function()? _storageForSession;
  final String? Function()? _browsePreferenceKey;
  String? _preferenceKey;
  int _preferenceRevision = 0;
  Future<void>? _readingPreferences;
  SharedPreferences? _preferences;
  RecommendBrowseFilter _filter = defaultRecommendBrowseFilter;
  final _hidden = <List<_WorkIdentity>>[];
  final _tabs = <RecommendFeedTab, _TabState>{};
  final _latestCaches = <RecommendFeedSource, _SourceCache>{};
  RecommendFeedStorage? _storage;
  bool _disposed = false;

  bool get _isSessionCurrent =>
      !_disposed &&
      (_storageForSession == null ||
          (_storage != null && identical(_storage, _storageForSession())));

  List<RecommendApiItem> itemsFor(RecommendFeedTab tab) {
    final groups = _isSessionCurrent ? _tabs[tab]?.groups : null;
    if (groups == null) return const [];
    return [
      for (final group in groups)
        if (!_hidden.any(
          (saved) =>
              group.identities.any((identity) => identity.matches(saved)),
        ))
          group.item,
    ];
  }

  RecommendBrowseFilter get browseFilter => _filter;

  Future<void> loadBrowsePreferences() async {
    _syncSession();
    await _readingPreferences;
  }

  Future<bool> setBrowseFilter(RecommendBrowseFilter value) {
    if (!_isSessionCurrent) return Future.value(false);
    _filter = value;
    notifyListeners();
    return _savePreferences();
  }

  bool canHide(RecommendFeedTab tab, RecommendApiItem item) =>
      _tabs[tab]?.groups.any(
        (group) =>
            identical(group.item, item) &&
            group.identities.any((identity) => identity.canMatch),
      ) ??
      false;

  Future<bool> hide(RecommendFeedTab tab, RecommendApiItem item) async {
    if (!_isSessionCurrent) return false;
    final group = _tabs[tab]?.groups
        .where((group) => identical(group.item, item))
        .firstOrNull;
    if (group == null || !canHide(tab, item)) return false;
    _hidden.add(group.identities);
    notifyListeners();
    return _savePreferences();
  }

  Future<void> _readPreferences(String key, int revision) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (_disposed || revision != _preferenceRevision) return;
      _preferences = preferences;
      final raw = preferences.getString(key);
      if (raw == null) return;
      final data = jsonDecode(raw);
      if (data is! Map) return;
      final minimum = data['minimumRating'];
      _filter = (
        hideLibrary: data['hideLibrary'] == true,
        hideSubscribed: data['hideSubscribed'] == true,
        minimumRating: minimum is num && minimum >= 0 && minimum <= 10
            ? minimum.toDouble()
            : 0.0,
      );
      final hidden = data['hidden'];
      if (hidden is List) {
        for (final group in hidden.whereType<List>()) {
          final identities = group
              .whereType<Map>()
              .map(_WorkIdentity.fromJson)
              .where((identity) => identity.canMatch)
              .toList();
          if (identities.isNotEmpty) _hidden.add(identities);
        }
      }
    } catch (_) {
      // 旧版没有单独的浏览偏好，读取失败时仍可使用默认推荐。
    }
  }

  Future<bool> _savePreferences() async {
    final key = _preferenceKey;
    final preferences = _preferences;
    if (key == null) return _browsePreferenceKey == null;
    if (preferences == null) return false;
    try {
      return await preferences.setString(
        key,
        jsonEncode({
          'hideLibrary': _filter.hideLibrary,
          'hideSubscribed': _filter.hideSubscribed,
          'minimumRating': _filter.minimumRating,
          'hidden': [
            for (final group in _hidden)
              [for (final identity in group) identity.toJson()],
          ],
        }),
      );
    } catch (_) {
      return false;
    }
  }

  bool loadingFor(RecommendFeedTab tab) =>
      _isSessionCurrent && _tabs[tab]?.operation != null;

  bool hasMoreFor(RecommendFeedTab tab, {bool retryFailed = true}) =>
      _isSessionCurrent &&
      (_tabs[tab]?.sources.values.any(
            (source) => source.hasMore && (retryFailed || !source.failed),
          ) ??
          true);

  String? errorFor(RecommendFeedTab tab) {
    if (!_isSessionCurrent) return '当前帐号无发现内容权限';
    final sources = _tabs[tab]?.sources.values;
    final failed = sources?.where((source) => source.failed).length ?? 0;
    if (failed == 0) return null;
    return failed == tab.sources.length ? '榜单加载失败，请重试' : '部分榜单加载失败，请重试';
  }

  void sessionChanged() {
    if (_syncSession()) notifyListeners();
  }

  bool _syncSession() {
    if (_disposed) return false;
    final storage = _storageForSession?.call();
    final preferenceKey = _browsePreferenceKey?.call();
    final preferenceChanged = preferenceKey != _preferenceKey;
    if (preferenceChanged) {
      _preferenceKey = preferenceKey;
      _preferences = null;
      _filter = defaultRecommendBrowseFilter;
      _hidden.clear();
      _preferenceRevision++;
      _readingPreferences = preferenceKey == null
          ? null
          : _readPreferences(preferenceKey, _preferenceRevision);
    }
    if (identical(storage, _storage)) return preferenceChanged;
    _storage = storage;
    _tabs.clear();
    _latestCaches.clear();
    return true;
  }

  Future<void> ensureLoaded(RecommendFeedTab tab) => _run(tab, initial: true);

  Future<void> refresh(RecommendFeedTab tab) => _run(tab, refresh: true);

  Future<void> loadMore(RecommendFeedTab tab, {bool retryFailed = true}) =>
      _run(tab, retryFailed: retryFailed);

  Future<void> _run(
    RecommendFeedTab tab, {
    bool initial = false,
    bool refresh = false,
    bool retryFailed = true,
  }) {
    final changed = _syncSession();
    if (!_isSessionCurrent) {
      if (changed) notifyListeners();
      return Future.value();
    }
    final storage = _storage;
    final state = _tabs.putIfAbsent(
      tab,
      () => _TabState({
        for (final source in tab.sources)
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
        final cache = _latestCaches[source] = _SourceCache(
          forceFirstPage: true,
        );
        sources[source] = _SourceState(cache, replacing: true);
      } else if (progress.hasMore &&
          (retryFailed || !progress.failed) &&
          (!initial || progress.nextPage == 1 || progress.failed)) {
        sources[source] = progress;
      }
    }
    if (sources.isEmpty) return Future.value();

    late final Future<void> operation;
    bool isCurrent() =>
        _isSessionCurrent &&
        identical(_storage, storage) &&
        identical(state.operation, operation);
    operation =
        Future<void>.microtask(() async {
          await _readingPreferences;
          if (!isCurrent()) return;
          final today = _now();
          var rebuilding = refresh;
          if (!refresh &&
              storage != null &&
              sources.values.any(_needsStoredPage)) {
            final stored = await _readStoredPages(storage, today);
            if (!isCurrent()) return;
            if (_restore(state, sources, stored, today)) {
              rebuilding = true;
              notifyListeners();
            }
          }
          final batches = await Future.wait([
            for (final entry in sources.entries)
              _read(entry.key, entry.value, today, storage, isCurrent),
          ]);
          if (!isCurrent()) return;
          _apply(state, sources, batches, rebuild: rebuilding);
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

  Future<Map<RecommendFeedSource, FeedSnapshot>> _readStoredPages(
    RecommendFeedStorage storage,
    DateTime today,
  ) async {
    try {
      return await storage.read(today).timeout(_cacheReadLimit);
    } catch (_) {
      return const {};
    }
  }

  static bool _needsStoredPage(_SourceState progress) =>
      progress.nextPage == 1 &&
      !progress.failed &&
      !progress.replacing &&
      !progress.cache.firstPageResolved;

  bool _restore(
    _TabState state,
    Map<RecommendFeedSource, _SourceState> sources,
    Map<RecommendFeedSource, FeedSnapshot> stored,
    DateTime today,
  ) {
    final restored = <RecommendFeedSource, List<RecommendApiItem>>{};
    final adopted = <RecommendFeedSource>[];
    for (final entry in sources.entries) {
      final source = entry.key;
      final progress = entry.value;
      final snapshot = stored[source];
      if (snapshot == null || !_needsStoredPage(progress)) continue;
      final page = snapshot.page;
      final items = page.items
          .where((item) => recommendItemIsEligible(source, item, today))
          .toList();
      if (page.items.isNotEmpty && items.isEmpty) continue;
      if (items.isNotEmpty) restored[source] = items;
      if (snapshot.isFresh && !progress.cache.requestsFirstPage) {
        progress.cache.seed(source, (items: items, hasMore: page.hasMore));
        progress.nextPage = 2;
        progress.hasMore = page.hasMore;
        adopted.add(source);
      } else {
        progress.replacing = items.isNotEmpty;
      }
    }
    sources.removeWhere((source, _) => adopted.contains(source));
    if (restored.isEmpty) return false;
    state.entries = [...state.entries, ..._interleave(restored)];
    state.groups = _itemGroups(state.entries);
    return true;
  }

  Future<FeedPage> _loadAndSavePage(
    _SourceCache cache,
    RecommendFeedSource source,
    int page,
    RecommendFeedStorage? storage,
  ) async {
    final data = await _loadPage(source, page);
    bool canSave() =>
        _isSessionCurrent &&
        identical(_storage, storage) &&
        identical(_latestCaches[source], cache);
    if (storage != null && page == 1 && canSave()) {
      unawaited(_savePage(storage, source, data, canSave));
    }
    return data;
  }

  Future<void> _savePage(
    RecommendFeedStorage storage,
    RecommendFeedSource source,
    FeedPage page,
    bool Function() isCurrent,
  ) async {
    try {
      await storage.write(source, page, now: _now(), isCurrent: isCurrent);
    } catch (_) {
      // 推荐请求不依赖本地缓存写入成功。
    }
  }

  Future<_SourceBatch> _read(
    RecommendFeedSource source,
    _SourceState progress,
    DateTime today,
    RecommendFeedStorage? storage,
    bool Function() isCurrent,
  ) async {
    var nextPage = progress.nextPage;
    var hasMore = true;
    var items = const <RecommendApiItem>[];
    var failed = false;
    for (var read = 0; read < _emptyPageLimit && hasMore; read++) {
      if (!isCurrent()) break;
      try {
        final page = await progress.cache.read(
          source,
          nextPage,
          (source, page) =>
              _loadAndSavePage(progress.cache, source, page, storage),
        );
        nextPage++;
        hasMore = page.hasMore;
        items = page.items
            .where((item) => recommendItemIsEligible(source, item, today))
            .toList();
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
    required bool rebuild,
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
        continue;
      }
      if (progress.replacing) {
        replacements.add(source);
        progress.replacing = false;
      }
      incoming[source] = batch.items;
    }
    if (incoming.isEmpty) return;
    if (rebuild) {
      state.entries = _interleave({
        for (final source in state.sources.keys)
          source:
              incoming[source] ??
              [
                for (final (previousSource, item) in state.entries)
                  if (previousSource == source) item,
              ],
      }).toList();
    } else {
      state.entries = [
        for (final entry in state.entries)
          if (!replacements.contains(entry.$1)) entry,
        ..._interleave(incoming),
      ];
    }
    state.groups = _itemGroups(state.entries);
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
  List<_WorkGroup> groups = const [];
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
  _SourceCache({this.forceFirstPage = false});

  // 标签页各自推进页码，复用同一代榜单已缓存或正在请求的页。
  final _pages = <int, Future<FeedPage>>{};
  final _signatures = <List<_StrongKey>>[];
  final bool forceFirstPage;
  bool firstPageResolved = false;
  bool get requestsFirstPage => forceFirstPage || _pages.containsKey(1);

  void seed(RecommendFeedSource source, FeedPage page) {
    firstPageResolved = true;
    _pages[1] = Future.value(_remember(source, page));
  }

  FeedPage _remember(RecommendFeedSource source, FeedPage page) {
    if (page.items.isEmpty) return page;
    final signature = <_StrongKey>[];
    for (final item in page.items) {
      final id = _strongKeys(
        source,
        item,
        _mediaType(source, item),
      ).firstOrNull;
      if (id == null) return page;
      signature.add(id);
    }
    if (_signatures.any((seen) => listEquals(seen, signature))) {
      return (items: const [], hasMore: false);
    }
    _signatures.add(signature);
    return page;
  }

  Future<FeedPage> read(
    RecommendFeedSource source,
    int page,
    FeedPageLoader loadPage,
  ) {
    return _pages.putIfAbsent(page, () async {
      try {
        final result = await Future<FeedPage>.sync(
          () => loadPage(source, page),
        );
        if (page == 1) firstPageResolved = true;
        return _remember(source, result);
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

bool recommendItemIsEligible(
  RecommendFeedSource source,
  RecommendApiItem item,
  DateTime today,
) {
  if (source.catalog != 'themoviedb') return true;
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

class _WorkGroup {
  _WorkGroup(this.item);

  final RecommendApiItem item;
  final identities = <_WorkIdentity>[];
  final catalogs = <String>{};
  final namespaces = <String>{};
}

List<_WorkGroup> _itemGroups(List<_FeedEntry> entries) {
  final groups = <_WorkGroup>[];
  final byId = <_StrongKey, _WorkGroup>{};
  final byTitle = <_TitleKey, Set<_WorkGroup>>{};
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
    var seen = ids.map((id) => byId[id]).nonNulls.firstOrNull;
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
    final group = seen ?? _WorkGroup(item);
    if (seen == null) groups.add(group);
    group.identities.add(
      _WorkIdentity(
        catalog: source.catalog,
        ids: {for (final (type, namespace, id) in ids) '$type:$namespace:$id'},
        title: titleKey == null
            ? null
            : jsonEncode([titleKey.$1, titleKey.$2, titleKey.$3]),
      ),
    );
    group.catalogs.add(source.catalog);
    for (final id in ids) {
      group.namespaces.add(id.$2);
      byId.putIfAbsent(id, () => group);
    }
    if (titleKey != null) {
      byTitle.putIfAbsent(titleKey, () => {}).add(group);
    }
  }
  return groups;
}

class _WorkIdentity {
  const _WorkIdentity({required this.catalog, required this.ids, this.title});

  factory _WorkIdentity.fromJson(Map data) => _WorkIdentity(
    catalog: data['catalog'] is String ? data['catalog'] as String : '',
    ids: (data['ids'] is List ? data['ids'] as List : const [])
        .whereType<String>()
        .toSet(),
    title: data['title'] is String ? data['title'] as String : null,
  );

  final String catalog;
  final Set<String> ids;
  final String? title;

  bool get canMatch => ids.isNotEmpty || title != null;

  Map<String, Object?> toJson() => {
    'catalog': catalog,
    'ids': ids.toList(),
    if (title != null) 'title': title,
  };

  bool matches(List<_WorkIdentity> saved) {
    if (saved.any((entry) => ids.any(entry.ids.contains))) return true;
    if (title == null || !saved.any((entry) => entry.title == title)) {
      return false;
    }
    final namespaces = ids.map(_namespace).toSet();
    if (saved.any(
      (entry) => entry.ids.map(_namespace).any(namespaces.contains),
    )) {
      return false;
    }
    return saved.every((entry) => entry.catalog != catalog) ||
        (ids.isEmpty &&
            saved.any(
              (entry) =>
                  entry.catalog == catalog &&
                  entry.ids.isEmpty &&
                  entry.title == title,
            ));
  }

  static String _namespace(String key) =>
      key.split(':').elementAtOrNull(1) ?? '';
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
