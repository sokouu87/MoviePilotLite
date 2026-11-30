import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:get/get.dart';
import 'package:moviepilot_mobile/modules/subscribe/controllers/subscribe_service.dart';
import 'package:moviepilot_mobile/utils/toast_util.dart';

import '../controllers/recommend_api_item_ext.dart';
import '../controllers/recommend_controller.dart';
import '../models/recommend_api_item.dart';
import '../models/recommend_feed.dart';
import '../widgets/recommend_item_card.dart';

class RecommendPage extends StatefulWidget {
  const RecommendPage({
    super.key,
    this.scrollController,
    this.feed,
    this.floatingBarInset = 0,
  });

  final ScrollController? scrollController;
  final RecommendFeed? feed;
  final double floatingBarInset;

  @override
  State<RecommendPage> createState() => _RecommendPageState();
}

class _RecommendPageState extends State<RecommendPage>
    with SingleTickerProviderStateMixin {
  static const _tabs = RecommendFeedTab.values;
  static const _tabletWidth = 600.0;
  static const _gridSpacing = 12.0;
  static const _posterAspectRatio = 2 / 3;
  static const _tabFontSize = 13.0;
  static const _prefetchExtent = 280.0;

  final _wallStorage = PageStorageBucket();
  final _localScrollController = ScrollController();
  final _pagination = <RecommendFeedTab, _WallPagination>{};
  late final TabController _tabsController;
  late RecommendFeed _feed;
  RecommendFeedTab _tab = RecommendFeedTab.combined;
  bool _visible = false;

  ScrollController get _wallController =>
      widget.scrollController ?? _localScrollController;

  @override
  void initState() {
    super.initState();
    _tabsController = TabController(length: _tabs.length, vsync: this)
      ..addListener(_selectTab);
    _feed = widget.feed ?? Get.find<RecommendController>().feed;
  }

  @override
  void didUpdateWidget(covariant RecommendPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.feed != oldWidget.feed) {
      _feed = widget.feed ?? Get.find<RecommendController>().feed;
      _pagination.clear();
      if (_visible) _activateTab(_tab);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible =
        Visibility.of(context) && (ModalRoute.isCurrentOf(context) ?? true);
    if (_visible) {
      _activateTab(_tab);
    } else {
      _pagination[_tab]?.approachingEnd = false;
    }
  }

  @override
  void dispose() {
    _tabsController.dispose();
    _localScrollController.dispose();
    super.dispose();
  }

  void _activateTab(RecommendFeedTab tab) {
    if (_pagination.containsKey(tab)) return;
    _pagination[tab] = _WallPagination();
    unawaited(_feed.ensureLoaded(tab));
  }

  void _selectTab() {
    final tab = _tabs[_tabsController.index];
    if (tab == _tab) return;
    if (_wallController.hasClients) {
      final position = _wallController.position;
      // 惯性滚动期间切换也要保存，常规滚动只在结束时写入 PageStorage。
      if (position.isScrollingNotifier.value) position.jumpTo(position.pixels);
      _wallStorage.writeState(position.context.storageContext, position.pixels);
    }
    _pagination[_tab]?.approachingEnd = false;
    setState(() => _tab = tab);
    if (_visible) _activateTab(tab);
  }

  bool _onWallScroll(RecommendFeedTab tab, ScrollNotification notification) {
    if (notification.depth != 0 || tab != _tab || !_visible) return false;
    final paging = _pagination[tab]!;
    if (notification is UserScrollNotification) {
      if (notification.direction == ScrollDirection.reverse) {
        paging.unchangedBatches = 0;
      } else if (notification.direction == ScrollDirection.forward) {
        paging.approachingEnd = false;
      }
    }
    final delta = switch (notification) {
      ScrollUpdateNotification(:final scrollDelta) => scrollDelta ?? 0,
      OverscrollNotification(:final overscroll) => overscroll,
      _ => 0,
    };
    if (delta > 0 && notification.metrics.extentAfter <= _prefetchExtent) {
      paging.approachingEnd = true;
      _schedulePagination(tab, paging);
    }
    return false;
  }

  void _schedulePagination(
    RecommendFeedTab tab,
    _WallPagination paging, {
    bool underfilled = false,
  }) {
    if ((!underfilled && !paging.approachingEnd) ||
        paging.scheduled ||
        !_canLoadMore(tab, paging)) {
      return;
    }
    final feed = _feed;
    paging.scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      paging.scheduled = false;
      if (!mounted || !identical(_feed, feed) || !_canLoadMore(tab, paging)) {
        return;
      }
      if (!underfilled &&
          (!paging.approachingEnd ||
              !_wallController.hasClients ||
              _wallController.position.extentAfter > _prefetchExtent)) {
        paging.approachingEnd = false;
        return;
      }
      unawaited(_loadNextPage(tab, paging));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _canLoadMore(RecommendFeedTab tab, _WallPagination paging) =>
      _visible &&
      tab == _tab &&
      !paging.paused &&
      _feed.hasMoreFor(tab) &&
      !_feed.loadingFor(tab) &&
      _feed.errorFor(tab) == null;

  Future<void> _loadNextPage(
    RecommendFeedTab tab,
    _WallPagination paging,
  ) async {
    final feed = _feed;
    if (feed.loadingFor(tab)) return;
    final generation = paging.generation;
    final lengthBefore = feed.itemsFor(tab).length;
    await feed.loadMore(tab);
    if (!mounted ||
        !identical(feed, _feed) ||
        generation != paging.generation) {
      return;
    }
    paging.unchangedBatches = feed.itemsFor(tab).length > lengthBefore
        ? 0
        : paging.unchangedBatches + 1;
  }

  Future<void> _refresh(RecommendFeedTab tab, _WallPagination paging) {
    paging.generation++;
    paging.unchangedBatches = 0;
    paging.approachingEnd = false;
    return _feed.refresh(tab);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = theme.platform == TargetPlatform.iOS;
    final fontSize = MediaQuery.textScalerOf(context).scale(_tabFontSize);
    final hitHeight = math.max(
      ios ? 44.0 : kMinInteractiveDimension,
      fontSize * 1.5 + 16,
    );
    final barHeight = math.max(ios ? 34.0 : 40.0, fontSize * 1.5 + 8);
    final navInset =
        MediaQuery.paddingOf(context).bottom + widget.floatingBarInset;
    final wallInset = navInset + hitHeight;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(
          fit: StackFit.expand,
          children: [
            PageStorage(
              bucket: _wallStorage,
              child: ListenableBuilder(
                listenable: _feed,
                builder: (context, _) => TabBarView(
                  controller: _tabsController,
                  children: [
                    for (final tab in _tabs)
                      _pagination.containsKey(tab)
                          ? _buildWall(context, tab, wallInset)
                          : const Center(
                              child: CircularProgressIndicator.adaptive(),
                            ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: navInset,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 540),
                  child: _buildTabBar(
                    context,
                    ios,
                    fontSize,
                    hitHeight,
                    barHeight,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTabBar(
    BuildContext context,
    bool ios,
    double fontSize,
    double hitHeight,
    double barHeight,
  ) {
    final colors = Theme.of(context).colorScheme;
    const radius = 32.0;
    const rounded = BorderRadius.all(Radius.circular(radius));
    final track = DecoratedBox(
      decoration: BoxDecoration(
        color: ios
            ? colors.surface.withValues(alpha: 0.82)
            : colors.surfaceContainerHigh,
        borderRadius: rounded,
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.6)),
      ),
      child: const SizedBox.expand(),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - 4;
        double labelWidth(String label) => math.max(
          ios ? 44.0 : kMinInteractiveDimension,
          label.length * fontSize + 12,
        );
        final compact =
            _tabs.fold(0.0, (sum, t) => sum + labelWidth(t.label)) > width;
        final labels = [
          for (final tab in _tabs) compact ? _compactTabLabel(tab) : tab.label,
        ];
        final widths = labels.map(labelWidth).toList();
        final spare = math.max(
          0.0,
          (width - widths.fold(0.0, (a, b) => a + b)) / _tabs.length,
        );
        return Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              left: 0,
              right: 0,
              height: barHeight,
              child: ios
                  ? ClipRRect(
                      borderRadius: rounded,
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                        child: track,
                      ),
                    )
                  : track,
            ),
            Material(
              type: MaterialType.transparency,
              child: TabBar(
                controller: _tabsController,
                isScrollable: true,
                tabAlignment: TabAlignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 2),
                labelPadding: EdgeInsets.zero,
                dividerHeight: 0,
                dividerColor: Colors.transparent,
                labelColor: colors.onSurface,
                unselectedLabelColor: ios
                    ? colors.onSurface
                    : colors.onSurfaceVariant,
                labelStyle: const TextStyle(
                  fontSize: _tabFontSize,
                  fontWeight: FontWeight.w700,
                ),
                unselectedLabelStyle: const TextStyle(
                  fontSize: _tabFontSize,
                  fontWeight: FontWeight.w500,
                ),
                indicator: BoxDecoration(
                  color: ios
                      ? colors.onSurface.withValues(alpha: 0.09)
                      : Color.alphaBlend(
                          colors.primary.withValues(alpha: 0.2),
                          colors.surfaceContainerHigh,
                        ),
                  borderRadius: rounded,
                ),
                indicatorPadding: EdgeInsets.symmetric(
                  vertical: (hitHeight - barHeight) / 2 + 2,
                ),
                indicatorSize: TabBarIndicatorSize.tab,
                splashBorderRadius: rounded,
                tabs: [
                  for (final tab in _tabs)
                    Tab(
                      height: hitHeight,
                      child: SizedBox(
                        width: widths[tab.index] + spare,
                        child: Text(
                          labels[tab.index],
                          semanticsLabel: tab.label,
                          textAlign: TextAlign.center,
                          maxLines: 1,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  String _compactTabLabel(RecommendFeedTab tab) => switch (tab) {
    RecommendFeedTab.animation => '豆瓣动漫',
    RecommendFeedTab.domestic => '国产剧榜',
    _ => tab.label,
  };

  Widget _buildWall(
    BuildContext context,
    RecommendFeedTab tab,
    double bottomInset,
  ) {
    final paging = _pagination[tab]!;
    final items = _feed.itemsFor(tab);
    final loading = _feed.loadingFor(tab);
    final error = _feed.errorFor(tab);
    final hasMore = _feed.hasMoreFor(tab);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width < _tabletWidth ? 2 : (width ~/ 200).clamp(3, 8);
        final sidePadding = width < _tabletWidth ? 12.0 : 20.0;
        final cardWidth =
            (width - 2 * sidePadding - (columns - 1) * _gridSpacing) / columns;
        final cardHeight = cardWidth / _posterAspectRatio;
        final rows = (items.length + columns - 1) ~/ columns;
        final gridHeight =
            rows * cardHeight + math.max(0, rows - 1) * _gridSpacing;
        // 用海报高度判断首屏是否占满，底栏避让和状态提示不计入。
        _schedulePagination(
          tab,
          paging,
          underfilled: gridHeight + 12 < constraints.maxHeight - bottomInset,
        );

        final retry = hasMore
            ? () {
                paging.unchangedBatches = 0;
                unawaited(_loadNextPage(tab, paging));
              }
            : () => _refresh(tab, paging);

        return RefreshIndicator.adaptive(
          key: ValueKey(tab),
          onRefresh: () => _refresh(tab, paging),
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) => _onWallScroll(tab, notification),
            child: CustomScrollView(
              key: PageStorageKey(tab),
              controller: tab == _tab ? _wallController : null,
              primary: false,
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                if (items.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        sidePadding,
                        12,
                        sidePadding,
                        bottomInset + 12,
                      ),
                      child: Center(
                        child: loading
                            ? const CircularProgressIndicator.adaptive()
                            : error != null
                            ? _RetryNotice(message: error, onRetry: retry)
                            : Text(
                                hasMore && paging.paused ? '上滑继续浏览' : '暂无推荐内容',
                              ),
                      ),
                    ),
                  )
                else ...[
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      sidePadding,
                      12,
                      sidePadding,
                      0,
                    ),
                    sliver: SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisSpacing: _gridSpacing,
                        crossAxisSpacing: _gridSpacing,
                        childAspectRatio: _posterAspectRatio,
                      ),
                      itemCount: items.length,
                      itemBuilder: (context, index) {
                        final item = items[index];
                        final mediaKey = item.mediaKey;
                        if (tab == _tab && _visible && mediaKey.isNotEmpty) {
                          Get.find<SubscribeService>().prefetchSubscribeStatus(
                            mediaKey,
                            season: item.season,
                            title: item.title,
                          );
                        }
                        return RecommendItemCard(
                          item: item,
                          cardHeight: cardHeight,
                          cardRadius: 14,
                          onTap: () => _openDetail(item),
                        );
                      },
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      sidePadding,
                      0,
                      sidePadding,
                      bottomInset + 12,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: loading
                            ? const Center(
                                child: SizedBox.square(
                                  dimension: 22,
                                  child: CircularProgressIndicator.adaptive(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            : error != null
                            ? _RetryNotice(message: error, onRetry: retry)
                            : !hasMore || paging.paused
                            ? Text(
                                hasMore ? '上滑继续浏览' : '已到底',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodySmall,
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  void _openDetail(RecommendApiItem item) {
    final path = item.mediaKey;
    if (path.isEmpty) {
      ToastUtil.info('暂无可用详情信息');
      return;
    }
    final title =
        [item.title, item.en_title, item.original_title, item.original_name]
            .whereType<String>()
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty)
            .firstOrNull;
    Get.toNamed(
      '/media-detail',
      parameters: {
        'path': path,
        if (title != null) 'title': title,
        if (item.year?.isNotEmpty ?? false) 'year': item.year!,
        if (item.type?.isNotEmpty ?? false) 'type_name': item.type!,
      },
    );
  }
}

class _WallPagination {
  int generation = 0;
  int unchangedBatches = 0;
  bool approachingEnd = false;
  bool scheduled = false;

  // 筛选和去重后连续没有新海报时，等用户下一次前向滚动再读取。
  bool get paused => unchangedBatches >= 2;
}

class _RetryNotice extends StatelessWidget {
  const _RetryNotice({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 8,
    children: [
      Text(message, textAlign: TextAlign.center),
      TextButton(onPressed: onRetry, child: const Text('重试')),
    ],
  );
}
