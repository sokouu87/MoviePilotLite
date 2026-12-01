import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/modules/recommend/controllers/recommend_api_item_ext.dart';
import 'package:moviepilot_mobile/modules/recommend/models/recommend_api_item.dart';
import 'package:moviepilot_mobile/modules/subscribe/controllers/subscribe_service.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/services/media_library_status.dart';

class PosterStatusTitle extends StatelessWidget {
  const PosterStatusTitle({super.key, required this.item, required this.title});

  final RecommendApiItem item;
  final Widget title;

  @override
  Widget build(BuildContext context) {
    final app = Get.find<AppService>();
    return Obx(() {
      final revision = app.recommendSessionRevision.value;
      if (!app.hasRecommendSession) return title;
      final query = mediaLibraryQuery(item, preferTitleYear: true);
      return _SessionTitle(
        key: ValueKey((revision, query, item.subscribeKey)),
        item: item,
        query: query,
        revision: revision,
        title: title,
      );
    });
  }
}

class _SessionTitle extends StatefulWidget {
  const _SessionTitle({
    super.key,
    required this.item,
    required this.query,
    required this.revision,
    required this.title,
  });
  final RecommendApiItem item;
  final LibraryQuery query;
  final int revision;
  final Widget title;

  @override
  State<_SessionTitle> createState() => _SessionTitleState();
}

class _SessionTitleState extends State<_SessionTitle> {
  late final SubscribeService _service;
  Future<bool>? _library;

  @override
  void initState() {
    super.initState();
    _service = Get.isRegistered<SubscribeService>()
        ? Get.find<SubscribeService>()
        : Get.put(SubscribeService());
    final app = Get.find<AppService>();
    final revision = widget.revision;
    final query = widget.query;
    final item = widget.item;
    if (item.mediaKey.isNotEmpty) {
      _service.prefetchSubscribeStatus(
        item.mediaKey,
        season: item.season,
        title: item.title,
      );
    }
    // 缺少年份或类型时，同名作品不能可靠区分。
    if (query.title.isNotEmpty &&
        query.year.isNotEmpty &&
        query.type.isNotEmpty) {
      _library = _service.posterLibrary.lookup(
        query,
        revision,
        () => app.recommendSessionRevision.value == revision,
      );
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: _library,
    builder: (context, snapshot) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (snapshot.data == true)
          const Padding(
            padding: EdgeInsets.only(right: 3, top: 1),
            child: Icon(
              Icons.check_circle_rounded,
              size: 14,
              color: Color(0xFF81C784),
              semanticLabel: '已入库',
            ),
          ),
        if (widget.item.mediaKey.isNotEmpty)
          Obx(
            () =>
                _service
                        .subscribeStatusRx(widget.item.subscribeKey)
                        .value
                        ?.id ==
                    null
                ? const SizedBox.shrink()
                : const Padding(
                    padding: EdgeInsets.only(right: 3, top: 1),
                    child: Icon(
                      Icons.favorite_rounded,
                      size: 14,
                      color: Colors.redAccent,
                      semanticLabel: '已订阅',
                    ),
                  ),
          ),
        Expanded(child: widget.title),
      ],
    ),
  );
}
