import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/services/api_client.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/utils/image_cache_manager.dart';

const stillsListCacheDuration = Duration(minutes: 5);
final _positiveId = RegExp(r'^[1-9]\d{0,19}$');

bool validStillsSubject(String? id) => id != null && _positiveId.hasMatch(id);

String? _photoUrl(dynamic raw) {
  if (raw is! String || raw.length > 4096) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      uri.scheme != 'https' ||
      !uri.host.endsWith('.doubanio.com') ||
      uri.userInfo.isNotEmpty ||
      (uri.hasPort && uri.port != 443)) {
    return null;
  }
  return raw;
}

typedef DoubanStill = ({String id, String thumb, String large});

class DoubanStillsPage {
  const DoubanStillsPage(this.photos, this.nextStart, {this.fromCache = false});

  final List<DoubanStill> photos;
  final int? nextStart;
  final bool fromCache;

  factory DoubanStillsPage.parse(
    dynamic payload,
    int start, {
    bool cached = false,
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
      final thumb = _photoUrl(row['thumb']);
      final large = _photoUrl(row['large']);
      if (!validStillsSubject(id) || (thumb == null && large == null)) continue;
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
  required String subject,
  required String kind,
  required int start,
  required bool refresh,
}) async {
  bool active() =>
      scope.isNotEmpty &&
      Get.find<AppService>().agentCacheScopeKey.value == scope;
  if (!active()) throw StateError('账号已切换');
  final key = 'douban-stills-v1|$scope|$kind|$subject|$start';
  if (!kIsWeb && !refresh) {
    try {
      final info = await AppImageCacheManager.instance.getFileFromCache(key);
      if (info != null && info.validTill.isAfter(DateTime.now()) && active()) {
        final json = jsonDecode(await info.file.readAsString());
        return DoubanStillsPage.parse(json, start, cached: true);
      }
    } catch (_) {
      /* 缓存失效时重新请求。 */
    }
  }
  if (!active()) throw StateError('账号已切换');
  final res = await Get.find<ApiClient>().get<dynamic>(
    '/api/v1/plugin/DoubanStills/photos',
    queryParameters: {
      'subject_id': subject,
      'kind': kind,
      'start': start,
      'count': 32,
    },
    timeout: 15,
    skipUnauthorizedHandling: true,
  );
  if (res.statusCode != 200) throw ApiHttpException(res.statusCode ?? 0);
  if (!active()) throw StateError('账号已切换');
  final page = DoubanStillsPage.parse(res.data, start);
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
