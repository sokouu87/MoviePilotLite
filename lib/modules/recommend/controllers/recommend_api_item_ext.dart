import 'package:moviepilot_mobile/modules/recommend/models/recommend_api_item.dart';
import 'package:moviepilot_mobile/modules/subscribe/models/subscribe_lookup.dart';
import 'package:moviepilot_mobile/services/media_library_status.dart';
import 'package:moviepilot_mobile/utils/http_path_builder_util.dart';

extension RecommendApiItemExt on RecommendApiItem {
  String get mediaKey => HttpPathBuilderUtil.buildMediaPath(this);
  LibraryQuery? get posterLibraryQuery {
    final query = mediaLibraryQuery(this, preferTitleYear: true);
    return query.title.isNotEmpty &&
            query.year.isNotEmpty &&
            query.type.isNotEmpty
        ? query
        : null;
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
