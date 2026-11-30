import 'package:moviepilot_mobile/utils/media_identity_util.dart';

enum CalendarMediaKind {
  movie('电影'),
  series('电视剧');

  const CalendarMediaKind(this.label);
  final String label;
  static CalendarMediaKind? fromType(Object? raw) =>
      switch (raw?.toString().trim().toLowerCase()) {
        '电影' || 'movie' => movie,
        '电视剧' || '剧集' || 'tv' || 'tvshow' => series,
        _ => null,
      };
}

typedef CalendarSubscription = ({
  MediaIdentity identity,
  CalendarMediaKind kind,
  String title,
  String poster,
  String year,
  int? tmdbId,
  int season,
  String episodeGroup,
});

CalendarSubscription? calendarSubscription(Map<String, dynamic> raw) {
  final row = normalizeSubscribeJson(raw);
  final kind = CalendarMediaKind.fromType(row['type']);
  if (kind == null) return null;
  final tmdbId = int.tryParse('${row['tmdbid']}');
  final identity =
      MediaIdentity.parse(row['mediaid']?.toString()) ??
      [
        if (tmdbId != null && tmdbId > 0) 'tmdb:$tmdbId',
        if ((int.tryParse('${row['doubanid']}') ?? 0) > 0)
          "douban:${row['doubanid']}",
        if ((int.tryParse('${row['bangumiid']}') ?? 0) > 0)
          "bangumi:${row['bangumiid']}",
      ].map(MediaIdentity.parse).firstOrNull;
  if (identity == null) return null;
  final title = row['name']?.toString().trim() ?? '';
  final season = int.tryParse('${row['season']}');
  return (
    identity: identity,
    kind: kind,
    title: title.isEmpty ? kind.label : title,
    poster: row['poster']?.toString().trim() ?? '',
    year: row['year']?.toString().trim() ?? '',
    tmdbId: tmdbId != null && tmdbId > 0 ? tmdbId : null,
    season: season != null && season >= 0 ? season : 1,
    episodeGroup: row['episode_group']?.toString().trim() ?? '',
  );
}

extension CalendarSubscriptionKeys on CalendarSubscription {
  // TMDB 的电影与电视剧有各自独立的编号空间。
  String get mediaKey => '${kind.name}/${identity.legacyKey}';
  String get seasonKey => kind == CalendarMediaKind.movie
      ? mediaKey
      : '$mediaKey/$season/$episodeGroup';
}

/// MoviePilot 的 release_date / air_date 是日历日期；只有来源明确提供播出时间才显示钟点。
DateTime? releaseDay(Object? raw) {
  final value = raw is String ? raw.trim() : '';
  if (value.length < 10) return null;
  final date = value.substring(0, 10);
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) return null;
  final result = DateTime.tryParse(date);
  if (result == null || result.toIso8601String().substring(0, 10) != date) {
    return null;
  }
  return result;
}

String releaseDayLabel(DateTime? day) {
  if (day == null) return '日期待定';
  const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
  return '星期${weekdays[day.weekday - 1]}, ${day.year}年${day.month}月${day.day}日';
}

class CalendarRelease {
  const CalendarRelease({
    required this.subscription,
    required this.day,
    this.season,
    this.episode,
    this.episodeId,
    this.episodeTitle = '',
    this.airTime = '',
    this.poster = '',
  });

  final CalendarSubscription subscription;
  final DateTime? day;
  final int? season;
  final int? episode;
  final int? episodeId;
  final String episodeTitle;
  final String airTime;
  final String poster;

  String get episodeLabel => [
    if (season != null) 'S$season${episode == null ? '' : 'E$episode'}',
    if (episodeTitle.isNotEmpty) episodeTitle,
  ].join(' · ');

  String get _key {
    final key = subscription.mediaKey;
    if (subscription.kind == CalendarMediaKind.movie) return key;
    if (episodeId != null && episodeId! > 0) return '$key/id/$episodeId';
    return '$key/$season/$episode/${episode == null ? episodeTitle : ''}/$day';
  }

  factory CalendarRelease.fromEpisode(
    CalendarSubscription sub,
    Map<String, dynamic> raw,
  ) {
    final clock = raw['air_time']?.toString().trim() ?? '';
    return CalendarRelease(
      subscription: sub,
      day: releaseDay(raw['air_date']),
      season: int.tryParse('${raw['season_number']}') ?? sub.season,
      episode: int.tryParse('${raw['episode_number']}'),
      episodeId: int.tryParse('${raw['id']}'),
      episodeTitle: raw['name']?.toString().trim() ?? '',
      airTime:
          RegExp(r'^(?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d)?$').hasMatch(clock)
          ? clock.substring(0, 5)
          : '',
      poster: sub.poster,
    );
  }
}

typedef CalendarDay = ({DateTime? date, List<List<CalendarRelease>> shows});

List<CalendarDay> groupCalendarReleases(
  Iterable<CalendarRelease> releases, {
  DateTime? from,
  DateTime? until,
  CalendarMediaKind? kind,
}) {
  final days = <DateTime?, Map<String, List<CalendarRelease>>>{};
  final seen = <String>{};
  for (final release in releases) {
    final day = release.day;
    if (kind != null && release.subscription.kind != kind) continue;
    if (from != null && day != null && day.isBefore(from)) continue;
    if (until != null && (day == null || day.isAfter(until))) continue;
    if (!seen.add(release._key)) continue;
    final groups = days.putIfAbsent(day, () => {});
    final groupKey = day == null ? release._key : release.subscription.mediaKey;
    groups.putIfAbsent(groupKey, () => []).add(release);
  }
  final dates = days.keys.toList()
    ..sort((a, b) {
      if (a == b) return 0;
      if (a == null) return 1;
      if (b == null) return -1;
      return a.compareTo(b);
    });
  return [
    for (final date in dates)
      (
        date: date,
        shows:
            [
              for (final episodes in days[date]!.values)
                episodes..sort((a, b) {
                  final season = (a.season ?? 0).compareTo(b.season ?? 0);
                  return season != 0
                      ? season
                      : (a.episode ?? 0).compareTo(b.episode ?? 0);
                }),
            ]..sort((a, b) {
              final timeA = a.first.airTime.isEmpty ? '24:00' : a.first.airTime;
              final timeB = b.first.airTime.isEmpty ? '24:00' : b.first.airTime;
              final time = timeA.compareTo(timeB);
              if (time != 0) return time;
              return a.first.subscription.title.compareTo(
                b.first.subscription.title,
              );
            }),
      ),
  ];
}
