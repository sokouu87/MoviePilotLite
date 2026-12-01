import 'dart:async';
import 'dart:collection';

import 'package:moviepilot_mobile/modules/recommend/models/recommend_api_item.dart';
import 'package:moviepilot_mobile/services/api_client.dart';
import 'package:moviepilot_mobile/utils/media_identity_util.dart';

typedef LibraryQuery = ({String title, String year, String type});
typedef PosterLibraryQuery = ({
  LibraryQuery metadata,
  String mediaKey,
  int? season,
});

LibraryQuery mediaLibraryQuery(
  RecommendApiItem item, {
  bool preferTitleYear = false,
}) {
  final title =
      [item.title, item.en_title, item.original_title, item.original_name]
          .whereType<String>()
          .map((value) => value.trim())
          .firstWhere((s) => s.isNotEmpty, orElse: () => '');
  final year = item.year?.trim() ?? '';
  return (
    title: title,
    year: year.isEmpty && preferTitleYear
        ? item.title_year?.trim() ?? ''
        : year,
    type: item.type?.trim() ?? '',
  );
}

Future<bool> fetchMediaLibraryStatus(
  ApiClient api,
  LibraryQuery query,
  String token, {
  String server = '',
  MediaIdentity? identity,
  bool background = false,
}) async {
  final response = await api.get<dynamic>(
    '$server/api/v1/mediaserver/exists',
    token: token,
    timeout: background ? 10 : null,
    skipUnauthorizedHandling: background,
    queryParameters: {
      if (query.title.isNotEmpty) 'title': query.title,
      if (query.year.isNotEmpty) 'year': query.year,
      if (query.type.isNotEmpty) 'mtype': query.type,
      if (identity != null) ...{
        'media_source': identity.source,
        'media_id': identity.id,
      },
    },
  );
  final raw = response.data;
  if (response.statusCode != 200 || raw is! Map || raw['success'] != true) {
    throw StateError('媒体入库状态查询失败');
  }
  final data = raw['data'];
  final item = data is Map ? data['item'] : null;
  final id = item is Map ? item['id'] : null;
  return id != null && id.toString().trim().isNotEmpty;
}

Future<bool> fetchPosterLibraryStatus(
  ApiClient api,
  PosterLibraryQuery query,
  String token, {
  required String server,
  required bool useV3,
  required bool Function() isCurrent,
}) async {
  if (!isCurrent()) return false;
  final identity = useV3 ? MediaIdentity.parse(query.mediaKey) : null;
  final metadata = query.metadata;
  final hasMetadata = metadata.title.isNotEmpty && metadata.year.isNotEmpty;
  if (!hasMetadata && identity == null) return false;

  final exists = await fetchMediaLibraryStatus(
    api,
    hasMetadata ? metadata : (title: '', year: '', type: metadata.type),
    token,
    server: server,
    identity: identity,
    background: true,
  );
  if (exists ||
      !isCurrent() ||
      identity == null ||
      identity.source == 'themoviedb') {
    return exists;
  }

  final kind = metadata.type == '电影' ? 'movie' : 'tv';
  final response = await api.get<dynamic>(
    '$server/api/v1/media/mapping',
    token: token,
    timeout: 10,
    skipUnauthorizedHandling: true,
    queryParameters: {
      'media_source': identity.source,
      'media_id': identity.id,
      'type': kind,
      if (query.season != null) 'season': query.season,
    },
  );
  if (!isCurrent() ||
      response.statusCode == 404 ||
      response.statusCode == 405) {
    return false;
  }
  if (response.statusCode != 200) throw StateError('媒体来源映射查询失败');
  final raw = response.data;
  if (raw is Map && raw['success'] == false) {
    throw StateError('媒体来源映射查询失败');
  }
  final mapping = raw is Map && raw.containsKey('success') ? raw['data'] : raw;
  if (mapping is! Map) return false;
  final tmdbId = int.tryParse(mapping['tmdb_id'].toString());
  final targetType = switch (mapping['tmdb_type']) {
    'tv' => '电视剧',
    'movie' => '电影',
    _ => '',
  };
  if (tmdbId == null || tmdbId < 1 || targetType.isEmpty) return false;
  return fetchMediaLibraryStatus(
    api,
    (title: '', year: '', type: targetType),
    token,
    server: server,
    identity: MediaIdentity(source: 'themoviedb', id: tmdbId.toString()),
    background: true,
  );
}

/// 海报按需查询；登录会话变化时，旧的排队请求失效，旧响应也无法写进新缓存。
class PosterLibraryStatus {
  PosterLibraryStatus(this.fetch, {DateTime Function()? now})
    : _now = now ?? DateTime.now;
  final Future<bool> Function(PosterLibraryQuery query) fetch;
  final DateTime Function() _now;
  final _cache = <PosterLibraryQuery, ({bool exists, DateTime time})>{};
  final _pending = <PosterLibraryQuery, Future<bool>>{};
  final _queue = Queue<Future<void> Function()>();
  int? _revision;
  int _active = 0;

  Future<bool> lookup(
    PosterLibraryQuery query,
    int revision,
    bool Function() isCurrent,
  ) {
    if (_revision != revision) {
      _cache.clear();
      _pending.clear();
      _revision = revision;
    }
    final cached = _cache[query];
    if (cached != null &&
        _now().difference(cached.time) < const Duration(minutes: 3)) {
      return Future.value(cached.exists);
    }
    final pending = _pending[query];
    if (pending != null) return pending;
    final result = Completer<bool>();
    _pending[query] = result.future;
    _queue.add(() async {
      try {
        if (!isCurrent()) {
          result.complete(false);
          return;
        }
        final exists = await fetch(query);
        if (isCurrent()) {
          _cache.remove(query);
          if (_cache.length >= 512) _cache.remove(_cache.keys.first);
          _cache[query] = (exists: exists, time: _now());
          result.complete(exists);
        } else {
          result.complete(false);
        }
      } catch (_) {
        result.complete(false);
      } finally {
        if (_revision == revision) _pending.remove(query);
      }
    });
    _drain();
    return result.future;
  }

  void _drain() {
    while (_active < 3 && _queue.isNotEmpty) {
      _active++;
      _queue.removeFirst()().whenComplete(() {
        _active--;
        _drain();
      });
    }
  }
}
