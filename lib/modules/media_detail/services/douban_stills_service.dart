import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/services/api_client.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/utils/image_cache_manager.dart';
import 'package:moviepilot_mobile/utils/image_request_headers.dart';

const stillsListCacheDuration = Duration(minutes: 5);
final _positiveId = RegExp(r'^[1-9]\d{0,19}$');
final _tmdbFile = RegExp(r'^[a-zA-Z0-9_-]{1,128}\.(?:jpe?g|png|webp)$');

enum StillSource { douban, tmdb }

bool validStillsSubject(String? id) => id != null && _positiveId.hasMatch(id);

String? _photoUrl(dynamic raw, StillSource source) {
  if (raw is! String || raw.length > 4096) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.userInfo.isNotEmpty ||
      (uri.hasPort && uri.port != 443)) {
    return null;
  }
  if (source == StillSource.tmdb) {
    if (uri.host != 'image.tmdb.org' ||
        !uri.path.startsWith('/t/p/') ||
        !_tmdbFile.hasMatch(uri.pathSegments.last)) {
      return null;
    }
  } else if (!uri.host.endsWith('.doubanio.com')) {
    return null;
  }
  return raw;
}

typedef DoubanStill = ({String id, String thumb, String large});

/// TMDB 图片优先沿当前账号的 MoviePilot 资源接口读取。
({String url, Map<String, String> headers})? tmdbStillProxy(
  String url, {
  required String? baseUrl,
  required String? cookie,
}) {
  if (_photoUrl(url, StillSource.tmdb) == null ||
      baseUrl == null ||
      cookie == null ||
      cookie.isEmpty) {
    return null;
  }
  final base = Uri.tryParse(baseUrl);
  if (base == null ||
      !{'http', 'https'}.contains(base.scheme) ||
      base.host.isEmpty ||
      base.userInfo.isNotEmpty) {
    return null;
  }
  final proxy = base
      .replace(
        path:
            '${base.path.replaceFirst(RegExp(r'/+$'), '')}/api/v1/system/cache/image',
        queryParameters: {'url': url},
      )
      .removeFragment()
      .toString();
  return (
    url: proxy,
    headers: buildImageRequestHeaders(
      proxy,
      serverBaseUrl: baseUrl,
      cookie: cookie,
    ),
  );
}

class DoubanStillsPage {
  const DoubanStillsPage(this.photos, this.nextStart, {this.fromCache = false});

  final List<DoubanStill> photos;
  final int? nextStart;
  final bool fromCache;

  factory DoubanStillsPage.parse(
    dynamic payload,
    int start, {
    bool cached = false,
    StillSource source = StillSource.douban,
  }) {
    if (payload is! Map ||
        payload['photos'] is! List ||
        payload['has_more'] is! bool) {
      throw const FormatException('剧照列表格式错误');
    }
    final rows = payload['photos'] as List;
    final photos = <DoubanStill>[];
    for (final row in rows.whereType<Map>()) {
      final id = row['id']?.toString();
      final thumb = _photoUrl(row['thumb'], source);
      final large = _photoUrl(row['large'], source);
      final validId = source == StillSource.douban
          ? validStillsSubject(id)
          : id != null && _tmdbFile.hasMatch(id);
      if (!validId || (thumb == null && large == null)) continue;
      photos.add((id: id!, thumb: thumb ?? large!, large: large ?? thumb!));
    }
    final next = payload['next_start'] ?? start + rows.length;
    return DoubanStillsPage(
      photos,
      payload['has_more'] == true && next is int && next > start ? next : null,
      fromCache: cached,
    );
  }
}

Future<DoubanStillsPage> loadDoubanStills({
  required String scope,
  required String? subject,
  required String kind,
  required int start,
  required bool refresh,
  StillSource source = StillSource.douban,
  String? tmdbId,
  int? season,
}) async {
  bool active() =>
      scope.isNotEmpty &&
      Get.find<AppService>().agentCacheScopeKey.value == scope;
  if (!active()) throw StateError('账号已切换');
  final key = source == StillSource.douban
      ? 'douban-stills-v1|$scope|$kind|$subject|$start'
      : 'tmdb-stills-v1|$scope|$kind|${subject ?? ''}|${tmdbId ?? ''}|${season ?? ''}|$start';
  if (!kIsWeb && !refresh) {
    try {
      final info = await AppImageCacheManager.instance.getFileFromCache(key);
      if (info != null && info.validTill.isAfter(DateTime.now()) && active()) {
        final json = jsonDecode(await info.file.readAsString());
        return DoubanStillsPage.parse(
          json,
          start,
          cached: true,
          source: source,
        );
      }
    } catch (_) {
      /* 缓存失效时重新请求。 */
    }
  }
  if (!active()) throw StateError('账号已切换');
  final res = await Get.find<ApiClient>().get<dynamic>(
    source == StillSource.douban
        ? '/api/v1/plugin/DoubanStills/photos'
        : '/api/v1/plugin/DoubanStills/tmdb_photos',
    queryParameters: {
      if (subject != null) 'subject_id': subject,
      if (source == StillSource.tmdb && tmdbId != null) 'tmdb_id': tmdbId,
      if (source == StillSource.tmdb && season != null) 'season': season,
      'kind': kind,
      'start': start,
      'count': 32,
    },
    timeout: 15,
    skipUnauthorizedHandling: true,
  );
  if (res.statusCode != 200) throw ApiHttpException(res.statusCode ?? 0);
  if (!active()) throw StateError('账号已切换');
  final page = DoubanStillsPage.parse(res.data, start, source: source);
  if (!kIsWeb && page.photos.isNotEmpty) {
    try {
      await AppImageCacheManager.instance.putFile(
        key,
        Uint8List.fromList(utf8.encode(jsonEncode(res.data))),
        key: key,
        maxAge: stillsListCacheDuration,
        fileExtension: 'json',
      );
    } catch (_) {
      /* 本次仍可展示已经取得的剧照。 */
    }
  }
  return page;
}
