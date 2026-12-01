import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:get/get.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart';
import 'package:moviepilot_mobile/modules/discover/pages/discover_page.dart';
import 'package:moviepilot_mobile/utils/toast_util.dart';
import 'package:moviepilot_mobile/widgets/floating_glass_surface.dart';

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
    this.categoryBarWidth,
    this.nativeGlass = false,
    this.initialExplore = false,
  });

  final ScrollController? scrollController;
  final RecommendFeed? feed;
  final double floatingBarInset;
  final double? categoryBarWidth;
  final bool nativeGlass;
  final bool initialExplore;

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
  RecommendFeedTab? _tab;
  bool _exploreVisited = false;
  bool _visible = false;

  ScrollController get _wallController =>
      widget.scrollController ?? _localScrollController;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialExplore ? null : RecommendFeedTab.combined;
    _exploreVisited = widget.initialExplore;
    _tabsController = TabController(
      length: _tabs.length + 1,
      initialIndex: widget.initialExplore ? 0 : 1,
      vsync: this,
    )..addListener(_selectTab);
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

  void _activateTab(RecommendFeedTab? tab) {
    if (tab == null || _pagination.containsKey(tab)) return;
    _pagination[tab] = _WallPagination();
    unawaited(_feed.ensureLoaded(tab));
  }

  void _selectTab() {
    final index = _tabsController.index;
    final tab = index == 0 ? null : _tabs[index - 1];
    if (tab == _tab) return;
    if (_wallController.hasClients) {
      final position = _wallController.position;
      // 惯性滚动期间切换也要保存，常规滚动只在结束时写入 PageStorage。
      if (position.isScrollingNotifier.value) position.jumpTo(position.pixels);
      _wallStorage.writeState(position.context.storageContext, position.pixels);
    }
    _pagination[_tab]?.approachingEnd = false;
    setState(() {
      _tab = tab;
      if (tab == null) _exploreVisited = true;
    });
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
      ios ? 66.0 : kMinInteractiveDimension * 1.5,
      fontSize * 1.5 + 16,
    );
    final barHeight = math.max(ios ? 51.0 : 60.0, fontSize * 1.5 + 8);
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
                    if (_exploreVisited)
                      DiscoverPage(
                        key: const PageStorageKey('recommend-explore'),
                        scrollController: _tab == null ? _wallController : null,
                        bottomInset: wallInset + 12,
                      )
                    else
                      const SizedBox.shrink(),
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
                child: SizedBox(
                  width: widget.categoryBarWidth ?? 540,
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final longestLabel = _tabs
            .map((tab) => tab.label.length)
            .reduce(math.max);
        final tabWidth = math.max(
          (constraints.maxWidth - 4) / _tabs.length,
          math.max(
            ios ? 44.0 : kMinInteractiveDimension,
            longestLabel * fontSize + 12,
          ),
        );
        return Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              left: 0,
              right: 0,
              height: barHeight,
              child: widget.nativeGlass
                  ? const NativeGlassSurface()
                  : const FloatingGlassSurface(
                      borderRadius: rounded,
                      child: SizedBox.expand(),
                    ),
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
                      : colors.primary.withValues(alpha: 0.12),
                  borderRadius: rounded,
                ),
                indicatorPadding: EdgeInsets.symmetric(
                  vertical: (hitHeight - barHeight) / 2 + 2,
                ),
                indicatorSize: TabBarIndicatorSize.tab,
                splashBorderRadius: rounded,
                tabs: [
                  Tab(
                    height: hitHeight,
                    child: SizedBox(
                      width: ios ? 44 : kMinInteractiveDimension,
                      child: const Tooltip(
                        message: '探索',
                        child: Icon(Icons.explore_outlined, size: 22),
                      ),
                    ),
                  ),
                  for (final tab in _tabs)
                    Tab(
                      height: hitHeight,
                      child: SizedBox(
                        width: tabWidth,
                        child: Text(
                          tab.label,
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
                        return RecommendItemCard(
                          item: item,
                          showPosterStatus: tab == _tab && _visible,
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
