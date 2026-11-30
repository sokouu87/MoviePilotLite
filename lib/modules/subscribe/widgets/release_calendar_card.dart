import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/modules/subscribe/controllers/subscribe_calendar_controller.dart';
import 'package:moviepilot_mobile/modules/subscribe/models/subscribe_calendar_models.dart';
import 'package:moviepilot_mobile/widgets/cached_image.dart';

Color calendarBackground(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? const Color(0xFF111921)
    : const Color(0xFFF3F7FB);

class CalendarDayHeading extends StatelessWidget {
  const CalendarDayHeading({
    super.key,
    required this.day,
    this.compact = false,
  });
  final DateTime? day;
  final bool compact;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      releaseDayLabel(day),
      style: TextStyle(
        color: Theme.of(context).brightness == Brightness.dark
            ? Colors.white
            : Colors.black,
        fontSize: compact ? 17 : 25,
        height: 1.22,
        fontWeight: FontWeight.w800,
        letterSpacing: -.45,
      ),
    ),
  );
}

class ReleaseCalendarCard extends StatefulWidget {
  const ReleaseCalendarCard({
    super.key,
    required this.releases,
    this.compact = false,
    this.grid = false,
    this.loadMetadata = true,
  });
  final List<CalendarRelease> releases;
  final bool compact;
  final bool grid;
  final bool loadMetadata;

  @override
  State<ReleaseCalendarCard> createState() => _ReleaseCalendarCardState();
}

class _ReleaseCalendarCardState extends State<ReleaseCalendarCard> {
  Future<Map<String, dynamic>>? _details;
  bool _scheduled = false;

  void _loadVisibleDetails() {
    if (_details != null || _scheduled || !widget.loadMetadata) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted || !widget.loadMetadata) return;
      final box = context.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport != null && !widget.compact) {
        // 分组列表可能布局屏外日期的首张卡。跳到今天时不要请求整段历史的媒体详情。
        final y = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
        if (!y.isFinite ||
            y + box.size.height <= 0 ||
            y >= viewport.paintBounds.height) {
          return;
        }
      }
      setState(() {
        _details = Get.find<SubscribeCalendarController>().presentationFor(
          widget.releases.first.subscription,
        );
      });
    });
  }

  @override
  void didUpdateWidget(covariant ReleaseCalendarCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.releases.first != oldWidget.releases.first) {
      _details = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    _loadVisibleDetails();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final foreground = dark ? Colors.white : Colors.black;
    final secondary = dark ? const Color(0xFFC1D2DE) : const Color(0xFF374B59);
    final releases = widget.releases;
    final item = releases.first;
    return Material(
      color: widget.grid
          ? Colors.transparent
          : dark
          ? const Color(0xFF20303E)
          : const Color(0xFFE4EEF6),
      borderRadius: BorderRadius.circular(widget.grid ? 5 : 10),
      clipBehavior: Clip.antiAlias,
      child: FutureBuilder<Map<String, dynamic>>(
        future: _details,
        builder: (context, snapshot) {
          final detail = snapshot.data;
          final networks = detail?['networks'];
          final platform = networks is List
              ? networks
                    .whereType<Map>()
                    .map((n) => n['name']?.toString().trim() ?? '')
                    .where((n) => n.isNotEmpty)
                    .toSet()
                    .join('、')
              : '';
          return InkWell(
            onTap: () => Get.toNamed(
              '/media-detail',
              parameters: {
                'path': item.subscription.identity.legacyKey,
                'type_name': item.subscription.kind.label,
                'title': item.subscription.title,
                if (item.subscription.year.isNotEmpty)
                  'year': item.subscription.year,
                if (item.poster.isNotEmpty) 'poster_path': item.poster,
              },
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _item(item, detail, platform, foreground, secondary),
                if (releases.length > 1)
                  Ink(
                    color: dark
                        ? const Color(0xFF263744)
                        : const Color(0xFFEBF3F8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        '+${releases.length - 1} 集',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: widget.grid ? 13 : 16,
                          height: 1.18,
                          color: foreground,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _item(
    CalendarRelease item,
    Map<String, dynamic>? detail,
    String platform,
    Color foreground,
    Color secondary,
  ) {
    final small = widget.compact || widget.grid;
    final summary = item.subscription.kind == CalendarMediaKind.movie
        ? '电影'
        : item.episodeLabel;
    final subtitle = TextStyle(
      color: secondary,
      fontSize: widget.grid
          ? 13
          : small
          ? 14
          : 16,
      height: 1.18,
    );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          item.subscription.title,
          maxLines: widget.grid ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: foreground,
            fontSize: widget.grid
                ? 15
                : small
                ? 17
                : 20,
            height: 1.16,
            fontWeight: FontWeight.w600,
          ),
        ),
        SizedBox(height: widget.grid ? 3 : 5),
        if (summary.isNotEmpty)
          Text(
            summary,
            maxLines: widget.grid ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: subtitle,
          ),
        if (item.airTime.isNotEmpty || platform.isNotEmpty)
          Text(
            [
              if (item.airTime.isNotEmpty) item.airTime,
              if (platform.isNotEmpty) '在 $platform 上',
            ].join(' '),
            maxLines: widget.grid ? 1 : 2,
            overflow: TextOverflow.ellipsis,
            style: subtitle,
          ),
      ],
    );
    final src = item.poster.isNotEmpty
        ? item.poster
        : detail?['poster_path']?.toString() ?? '';
    final placeholder = ColoredBox(
      color: secondary.withValues(alpha: .09),
      child: Center(
        child: Icon(
          item.subscription.kind == CalendarMediaKind.movie
              ? CupertinoIcons.film
              : CupertinoIcons.tv,
          color: secondary,
        ),
      ),
    );
    final cover = ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: AspectRatio(
        aspectRatio: 2 / 3,
        child: src.isEmpty
            ? placeholder
            : CachedImage(
                imageUrl: src.startsWith('/') && !src.startsWith('/api/')
                    ? 'https://image.tmdb.org/t/p/w342$src'
                    : src,
                fit: BoxFit.cover,
                placeholder: placeholder,
                errorWidget: placeholder,
              ),
      ),
    );
    if (widget.grid) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [cover, const SizedBox(height: 6), text],
      );
    }
    return Row(
      children: [
        SizedBox(width: widget.compact ? 54 : 80, child: cover),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
            child: text,
          ),
        ),
      ],
    );
  }
}
