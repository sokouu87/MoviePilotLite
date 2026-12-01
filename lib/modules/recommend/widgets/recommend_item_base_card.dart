import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/modules/recommend/controllers/recommend_api_item_ext.dart';
import 'package:moviepilot_mobile/modules/recommend/models/recommend_api_item.dart';
import 'package:moviepilot_mobile/modules/recommend/widgets/native_poster_context_menu.dart';
import 'package:moviepilot_mobile/modules/search/pages/search_mid_sheet.dart';
import 'package:moviepilot_mobile/modules/subscribe/controllers/subscribe_service.dart';
import 'package:moviepilot_mobile/modules/subscribe/models/subscribe_lookup.dart';
import 'package:moviepilot_mobile/modules/subscribe/models/subscribe_models.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/utils/toast_util.dart';

class RecommendItemBaseCard extends GetView<SubscribeService> {
  const RecommendItemBaseCard({
    super.key,
    required this.item,
    required this.child,
    this.enableContextMenu = true,
    this.onHide,
    this.nativeContextMenu = false,
    this.onPreviewTap,
    this.previewRadius = 14,
  });

  final RecommendApiItem? item;
  final Widget child;
  final bool enableContextMenu;
  final VoidCallback? onHide;
  final bool nativeContextMenu;
  final VoidCallback? onPreviewTap;
  final double previewRadius;

  @override
  Widget build(BuildContext context) {
    if (item == null || !enableContextMenu) return child;
    final content = Material(color: Colors.transparent, child: child);
    if (nativeContextMenu &&
        !kIsWeb &&
        defaultTargetPlatform == TargetPlatform.iOS) {
      return NativePosterContextMenu(
        menu: () => _nativeData(context),
        onFallback: (position) => _showActions(context, position),
        radius: previewRadius,
        child: content,
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () => _showActions(context, null),
      onSecondaryTapDown: (details) =>
          _showActions(context, details.globalPosition),
      child: content,
    );
  }

  NativePosterMenuData _nativeData(BuildContext context) {
    final actions = _menuActions(context);
    return (
      title: item?.title ?? '',
      actions: [
        for (final action in actions.labels.entries)
          {
            'id': action.key.name,
            'title': action.value.title,
            'symbol': action.value.symbol,
            'destructive': action.key == _PosterAction.hide,
          },
      ],
      select: (name) {
        final action = _PosterAction.values.firstWhereOrNull(
          (e) => e.name == name,
        );
        if (action != null) unawaited(actions.select(action));
      },
    );
  }

  _PosterMenuActions _menuActions(BuildContext context) {
    final app = Get.find<AppService>();
    final revision = app.recommendSessionRevision.value;
    final subscription = item!.subscription;
    final subscribeItem = app.canSubscribe
        ? controller.subscribeStatusRx(subscription).value
        : null;
    final isSubscribed = subscribeItem?.id != null;
    return (
      labels: {
        if (app.canSubscribe)
          _PosterAction.subscribe: (
            title: isSubscribed ? '取消订阅' : '订阅',
            symbol: isSubscribed ? 'heart.fill' : 'heart',
            icon: isSubscribed
                ? CupertinoIcons.heart_fill
                : CupertinoIcons.heart,
          ),
        if (app.canSearch)
          _PosterAction.search: (
            title: '搜索',
            symbol: 'magnifyingglass',
            icon: CupertinoIcons.search,
          ),
        if (onHide != null)
          _PosterAction.hide: (
            title: '从浏览推荐中删除',
            symbol: 'eye.slash',
            icon: CupertinoIcons.eye_slash,
          ),
      },
      select: (action) async {
        if (!context.mounted ||
            revision != app.recommendSessionRevision.value) {
          return;
        }
        switch (action) {
          case _PosterAction.subscribe:
            await _toggleSubscription(
              subscription,
              isSubscribed,
              subscribeItem,
            );
          case _PosterAction.search:
            await _openSearch();
          case _PosterAction.hide:
            onHide?.call();
          case _PosterAction.open:
            onPreviewTap?.call();
        }
      },
    );
  }

  Future<void> _showActions(BuildContext context, Offset? pointer) async {
    final menu = _menuActions(context);
    final colors = Theme.of(context).colorScheme;
    final sources = _sourceDisplays;
    final overview = item!.overview?.trim() ?? '';
    final entries = <PopupMenuEntry<_PosterAction>>[
      if (overview.isNotEmpty || sources.isNotEmpty)
        PopupMenuItem<_PosterAction>(
          enabled: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (overview.isNotEmpty)
                  Text(
                    overview,
                    style: TextStyle(
                      fontSize: 13,
                      color: colors.onSurfaceVariant,
                    ),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                  ),
                if (overview.isNotEmpty && sources.isNotEmpty)
                  const SizedBox(height: 6),
                if (sources.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final source in sources)
                        Text(
                          source.label,
                          style: TextStyle(
                            fontSize: 12,
                            color: source.color,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      for (final action in menu.labels.entries)
        _action(
          action.key,
          action.value.title,
          action.value.icon,
          action.key == _PosterAction.hide ? colors.error : colors.onSurface,
        ),
    ];
    if (entries.isEmpty) return;
    if (pointer == null) Feedback.forLongPress(context);

    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject() as RenderBox;
    final card = context.findRenderObject() as RenderBox;
    final origin =
        pointer ??
        card.localToGlobal(Offset(card.size.width / 2, card.size.height / 2));
    final anchor = overlay.globalToLocal(origin);
    final action = await showMenu<_PosterAction>(
      context: context,
      position: RelativeRect.fromSize(
        Rect.fromLTWH(anchor.dx, anchor.dy + 8, 0, 0),
        overlay.size,
      ),
      constraints: const BoxConstraints(minWidth: 208, maxWidth: 266),
      semanticLabel: '海报操作',
      color: colors.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      menuPadding: const EdgeInsets.symmetric(vertical: 6),
      popUpAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
              duration: Duration(milliseconds: 180),
              reverseDuration: Duration(milliseconds: 130),
            ),
      items: entries,
    );
    if (action != null) await menu.select(action);
  }

  PopupMenuItem<_PosterAction> _action(
    _PosterAction action,
    String label,
    IconData icon,
    Color color,
  ) => PopupMenuItem(
    value: action,
    height: 44,
    child: Row(
      children: [
        Expanded(
          child: Text(label, style: TextStyle(color: color, fontSize: 16)),
        ),
        const SizedBox(width: 12),
        Icon(icon, size: 20, color: color),
      ],
    ),
  );

  List<_SourceDisplay> get _sourceDisplays {
    final displays = <_SourceDisplay>[];

    void addDisplay(String label, Color color) {
      final exists = displays.any((item) => item.label == label);
      if (!exists) {
        displays.add(_SourceDisplay(label: label, color: color));
      }
    }

    final rawSource = item?.source?.trim().toLowerCase() ?? '';
    if (rawSource.contains('douban')) addDisplay('豆瓣', const Color(0xFF42A75C));
    if (rawSource.contains('imdb')) addDisplay('IMDb', const Color(0xFFF5C518));
    if (rawSource.contains('bangumi')) {
      addDisplay('Bangumi', const Color(0xFFF09199));
    }
    if (rawSource.contains('tmdb') || rawSource.contains('themoviedb')) {
      addDisplay('TMDB', const Color(0xFF01B4E4));
    }

    if ((item?.douban_id ?? '').trim().isNotEmpty) {
      addDisplay('豆瓣', const Color(0xFF42A75C));
    }
    if ((item?.imdb_id ?? '').trim().isNotEmpty) {
      addDisplay('IMDb', const Color(0xFFF5C518));
    }
    if ((item?.bangumi_id ?? '').trim().isNotEmpty) {
      addDisplay('Bangumi', const Color(0xFFF09199));
    }
    if ((item?.tmdb_id ?? '').trim().isNotEmpty) {
      addDisplay('TMDB', const Color(0xFF01B4E4));
    }

    return displays;
  }

  Future<void> _toggleSubscription(
    SubscribeLookup subscription,
    bool isSubscribed,
    SubscribeItem? subscribeItem,
  ) async {
    final app = Get.find<AppService>();
    final revision = app.recommendSessionRevision.value;
    final isTv = subscription.mtype == '电视剧';
    final (ok, subscribeId) = await controller.toggleMediaSubscribe(
      mediaKey: subscription.mediaKey,
      isTv: isTv,
      isSubscribed: isSubscribed,
      doubanid: item?.douban_id,
      name: subscription.title,
      season: subscription.season,
      tmdbid: item?.tmdb_id,
      year: subscription.year,
      subscribeId: subscribeItem?.id?.toString(),
    );
    if (revision != app.recommendSessionRevision.value) return;
    final title = item?.title ?? '';
    if (!ok) {
      ToastUtil.error(isSubscribed ? '$title 取消订阅失败' : '$title 订阅失败');
      return;
    }
    controller.refreshChangedSubscription(subscription);
    if (!isSubscribed && isTv && subscribeId != null) {
      ToastUtil.success(
        '$title 订阅成功',
        title: '订阅成功',
        duration: const Duration(seconds: 3),
        mainButtonText: '编辑',
        onMainButtonPressed: () {
          Get.toNamed(
            '/subscribe-edit',
            arguments: SubscribeItem(id: subscribeId),
          );
        },
      );
    } else {
      ToastUtil.success(isSubscribed ? '$title 取消订阅成功' : '$title 订阅成功');
    }
  }

  Future<void> _openSearch() async {
    if (!Get.find<AppService>().canSearch) {
      ToastUtil.info('当前帐号无资源搜索权限');
      return;
    }
    final searchKey = item?.mediaKey;
    final detail = item;
    final season = item?.season;
    final result = await Get.bottomSheet<({String area, List<int> sites})>(
      SiteSelectSheet(hasSegment: true),
      isScrollControlled: true,
    );
    if (result == null) return;
    final (area, sites) = (result.area, result.sites);
    if (sites.isEmpty) {
      ToastUtil.info('请至少选择一个站点');
      return;
    }
    var params = <String, String>{
      'mediaSearchKey': searchKey ?? '',
      'area': area,
      'sites': sites.join(','),
      'year': detail?.year ?? '',
      'mtype': detail?.type ?? 'movie',
      'title': detail?.title ?? '',
      if ((detail?.backdrop_path ?? '').isNotEmpty)
        'backdrop': detail!.backdrop_path!,
    };
    if (season != null) {
      params['season'] = season.toString();
    }
    Get.toNamed('/search-media-result', parameters: params);
  }
}

enum _PosterAction { subscribe, search, hide, open }

typedef _PosterMenuActions = ({
  Map<_PosterAction, ({String title, String symbol, IconData icon})> labels,
  Future<void> Function(_PosterAction) select,
});

class _SourceDisplay {
  const _SourceDisplay({required this.label, required this.color});

  final String label;
  final Color color;
}
