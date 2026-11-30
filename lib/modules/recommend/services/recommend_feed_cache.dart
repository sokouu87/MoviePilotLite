import 'dart:convert';

import 'package:moviepilot_mobile/modules/recommend/models/recommend_api_item.dart';
import 'package:moviepilot_mobile/modules/recommend/models/recommend_feed.dart';
import 'package:shared_preferences/shared_preferences.dart';

class RecommendFeedCache implements RecommendFeedStorage {
  RecommendFeedCache({required String server, required int userId})
    : _scope = _scopeKey(server, userId);

  static const _version = 1;
  static const _prefix = 'MoviePilotMobile.RecommendFirstPage';
  static const _freshFor = Duration(minutes: 30);
  static const _usableFor = Duration(days: 7);
  static const _itemLimit = 20;
  static const _maxLength = 64 * 1024;
  static final _writes = <String, Future<void>>{};
  final String? _scope;

  static String? normalizeServer(String? server) {
    final uri = Uri.tryParse(server?.trim() ?? '');
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      return null;
    }
    return uri.toString().replaceFirst(RegExp(r'/+$'), '');
  }

  static String? _scopeKey(String server, int userId) {
    final normalized = normalizeServer(server);
    if (normalized == null || userId <= 0) return null;
    final address = base64Url.encode(utf8.encode(normalized));
    return '$_prefix.$userId.$address';
  }

  String _key(RecommendFeedSource source) => '$_scope.${source.apiKey}';

  /// 调用方负责验证登录档案和发现权限。这里只检查对应账号可展示的首屏。
  static Future<bool> hasUsableFirstPage({
    required String server,
    required int userId,
  }) async {
    final cache = RecommendFeedCache(server: server, userId: userId);
    if (cache._scope == null) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      final now = DateTime.now();
      for (final source in RecommendFeedTab.combined.sources) {
        final snapshot = cache._readSource(prefs, source, now);
        if (snapshot?.page.items.isNotEmpty ?? false) return true;
      }
    } catch (_) {
      // 缓存读取失败，交给正常启动流程。
    }
    return false;
  }

  @override
  Future<Map<RecommendFeedSource, FeedSnapshot>> read(DateTime now) async {
    if (_scope == null) return const {};
    try {
      final prefs = await SharedPreferences.getInstance();
      final result = <RecommendFeedSource, FeedSnapshot>{};
      for (final source in RecommendFeedSource.values) {
        final snapshot = _readSource(prefs, source, now);
        if (snapshot != null) result[source] = snapshot;
      }
      return result;
    } catch (_) {
      return const {};
    }
  }

  FeedSnapshot? _readSource(
    SharedPreferences prefs,
    RecommendFeedSource source,
    DateTime now,
  ) {
    try {
      final raw = prefs.getString(_key(source));
      if (raw == null || raw.length > _maxLength) return null;
      final data = jsonDecode(raw);
      if (data is! Map<String, dynamic> ||
          data['version'] != _version ||
          data['fetchedAt'] is! int ||
          data['hasMore'] is! bool ||
          data['items'] is! List) {
        return null;
      }
      final age = now.millisecondsSinceEpoch - (data['fetchedAt'] as int);
      if (age < 0 || age >= _usableFor.inMilliseconds) return null;
      final rows = data['items'] as List;
      if (rows.length > _itemLimit) return null;
      final items = <RecommendApiItem>[];
      for (final row in rows) {
        if (row is! Map<String, dynamic>) return null;
        final item = RecommendApiItem.fromJson(row);
        if (_canShow(item) && recommendItemIsEligible(source, item, now)) {
          items.add(item);
        }
      }
      if (rows.isNotEmpty && items.isEmpty) return null;
      return (
        page: (items: items, hasMore: data['hasMore'] as bool),
        isFresh: age < _freshFor.inMilliseconds,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> write(
    RecommendFeedSource source,
    FeedPage page, {
    required DateTime now,
    required bool Function() isCurrent,
  }) {
    if (_scope == null) return Future.value();
    final key = _key(source);
    final pending = _writes[key] ?? Future<void>.value();
    late final Future<void> write;
    write = pending
        .then((_) async {
          try {
            final prefs = await SharedPreferences.getInstance();
            if (!isCurrent()) return;
            final items = [
              for (final item in page.items.take(_itemLimit))
                if (_canShow(item) &&
                    recommendItemIsEligible(source, item, now))
                  _project(item),
            ];
            if (items.isEmpty && page.items.isNotEmpty) return;
            final data = jsonEncode({
              'version': _version,
              'fetchedAt': now.millisecondsSinceEpoch,
              'hasMore': page.hasMore,
              'items': items,
            });
            if (data.length <= _maxLength) await prefs.setString(key, data);
          } catch (_) {
            // 缓存写入失败不会影响当前榜单。
          }
        })
        .whenComplete(() {
          if (identical(_writes[key], write)) _writes.remove(key);
        });
    _writes[key] = write;
    return write;
  }

  static bool _canShow(RecommendApiItem item) =>
      (item.title?.trim().isNotEmpty ?? false) ||
      _cacheImage(item.poster_path) != null;

  static String? _cacheImage(String? raw) {
    final value = raw?.trim();
    if (value == null || value.isEmpty || value.length > 768) return null;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.hasScheme && uri.scheme != 'https' && uri.scheme != 'http')) {
      return null;
    }
    return value;
  }

  static Map<String, Object?> _project(RecommendApiItem item) =>
      <String, Object?>{
        'source': item.source,
        'type': item.type,
        'title': _clip(item.title, 160),
        'en_title': _clip(item.en_title, 160),
        'original_title': _clip(item.original_title, 160),
        'original_name': _clip(item.original_name, 160),
        'year': _clip(item.year, 12),
        'title_year': _clip(item.title_year, 160),
        'season': item.season,
        'media_id': item.media_id,
        'mediaid_prefix': item.mediaid_prefix,
        'tmdb_id': item.tmdb_id,
        'imdb_id': item.imdb_id,
        'tvdb_id': item.tvdb_id,
        'douban_id': item.douban_id,
        'bangumi_id': item.bangumi_id,
        'release_date': item.release_date,
        'first_air_date': item.first_air_date,
        'poster_path': _cacheImage(item.poster_path),
        'backdrop_path': _cacheImage(item.backdrop_path),
        'vote_average': item.vote_average?.isFinite == true
            ? item.vote_average
            : null,
        'overview': _clip(item.overview, 360),
      }..removeWhere((key, value) => value == null || value == '');

  static String? _clip(String? value, int length) {
    if (value == null || value.length <= length) return value;
    return String.fromCharCodes(value.runes.take(length));
  }
}
