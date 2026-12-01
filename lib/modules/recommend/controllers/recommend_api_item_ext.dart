import 'package:moviepilot_mobile/modules/recommend/models/recommend_api_item.dart';
import 'package:moviepilot_mobile/modules/subscribe/models/subscribe_lookup.dart';
import 'package:moviepilot_mobile/services/media_library_status.dart';
import 'package:moviepilot_mobile/utils/http_path_builder_util.dart';
import 'package:moviepilot_mobile/utils/media_identity_util.dart';

final _libraryYear = RegExp(r'(?:^|[（(])(\d{4})[）)]?$');

extension RecommendApiItemExt on RecommendApiItem {
  String get mediaKey => HttpPathBuilderUtil.buildMediaPath(this);
  PosterLibraryQuery? get posterLibraryQuery {
    final query = mediaLibraryQuery(this, preferTitleYear: true);
    final type = subscriptionMediaType(query.type);
    if (type.isEmpty) return null;
    final year = _libraryYear.firstMatch(query.year)?.group(1) ?? '';
    final identity =
        MediaIdentity.parse('tmdb:${tmdb_id ?? ''}') ??
        MediaIdentity.parse(mediaKey);
    if (identity == null && (query.title.isEmpty || year.isEmpty)) return null;
    return (
      metadata: (title: query.title, year: year, type: type),
      mediaKey: identity?.legacyKey ?? '',
      season: type == '电视剧' && season != null && season! >= 0 ? season : null,
    );
  }

  SubscribeLookup get subscription {
    final fields = mediaLibraryQuery(this, preferTitleYear: true);
    return subscribeLookup(
      mediaKey,
      season: season,
      title: fields.title,
      mtype: fields.type,
      year: fields.year,
    );
  }
}
