import 'package:moviepilot_mobile/utils/media_identity_util.dart';

/// 同一组字段同时用于服务端匹配与本地缓存，电影和剧集可有相同 TMDB 编号。
typedef SubscribeLookup = ({
  String mediaKey,
  int? season,
  String title,
  String mtype,
  String year,
});

String subscriptionMediaType(String? raw) =>
    switch (raw?.trim().toLowerCase()) {
      '电影' || 'movie' => '电影',
      '电视剧' || '剧集' || 'tv' || 'series' => '电视剧',
      _ => '',
    };

SubscribeLookup subscribeLookup(
  String mediaKey, {
  int? season,
  String? title,
  String? mtype,
  String? year,
}) {
  final type = subscriptionMediaType(mtype);
  return (
    mediaKey: MediaIdentity.parse(mediaKey)?.legacyKey ?? mediaKey.trim(),
    season: type == '电影' ? null : season,
    title: title?.trim() ?? '',
    mtype: type,
    year: year?.trim() ?? '',
  );
}
