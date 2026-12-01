import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:get/get.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart';
import 'package:moviepilot_mobile/modules/discover/pages/discover_page.dart';
import 'package:moviepilot_mobile/modules/subscribe/controllers/subscribe_service.dart';
import 'package:moviepilot_mobile/modules/subscribe/models/subscribe_lookup.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/services/media_library_status.dart';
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
  final _libraryResults = <PosterLibraryQuery, bool?>{};
  final _subscriptionRequests = <SubscribeLookup>{};
  int? _statusRevision;
  late final TabController _tabsController;
  late RecommendFeed _feed;
  RecommendFeedTab? _tab;
  bool _exploreVisited = false;
  bool _onTab = false;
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
    _onTab = Visibility.of(context);
    _visible = _onTab && (ModalRoute.isCurrentOf(context) ?? true);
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
      unawaited(_loadNextPage(tab, paging, retryFailed: false));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _canLoadMore(RecommendFeedTab tab, _WallPagination paging) =>
      _visible &&
      tab == _tab &&
      !paging.paused &&
      !paging.checkingLibrary &&
      _feed.hasMoreFor(tab, retryFailed: false) &&
      !_feed.loadingFor(tab);

  Future<void> _loadNextPage(
    RecommendFeedTab tab,
    _WallPagination paging, {
    bool retryFailed = true,
  }) async {
    if (_feed.loadingFor(tab)) return;
    paging.previousVisibleCount = paging.visibleCount;
    await _feed.loadMore(tab, retryFailed: retryFailed);
  }

  Future<void> _refresh(RecommendFeedTab tab, _WallPagination paging) {
    paging.unchangedBatches = 0;
    paging.approachingEnd = false;
    paging.previousVisibleCount = null;
    _libraryResults.clear();
    _subscriptionRequests.clear();
    return _feed.refresh(tab);
  }

  Future<void> _showBrowseFilter() async {
    final feed = _feed;
    final app = Get.find<AppService>();
    final revision = app.recommendSessionRevision.value;
    await feed.loadBrowsePreferences();
    if (!mounted ||
        !identical(feed, _feed) ||
        app.recommendSessionRevision.value != revision) {
      return;
    }
    final filter = await showModalBottomSheet<RecommendBrowseFilter>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) =>
          _BrowseFilterSheet(initialFilter: feed.browseFilter),
    );
    if (!mounted ||
        filter == null ||
        !identical(feed, _feed) ||
        app.recommendSessionRevision.value != revision ||
        filter == feed.browseFilter) {
      return;
    }
    for (final paging in _pagination.values) {
      paging.unchangedBatches = 0;
      paging.previousVisibleCount = null;
    }
    _libraryResults.clear();
    _subscriptionRequests.clear();
    final saved = await feed.setBrowseFilter(filter);
    if (mounted && !saved) ToastUtil.error('筛选设置未能保存');
  }

  Future<void> _hide(RecommendFeedTab tab, RecommendApiItem item) async {
    final paging = _pagination[tab]!;
    paging.unchangedBatches = 0;
    paging.previousVisibleCount = null;
    final saved = await _feed.hide(tab, item);
    if (mounted && !saved) ToastUtil.error('删除设置未能保存');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = theme.platform == TargetPlatform.iOS;
    final fontSize = MediaQuery.textScalerOf(context).scale(_tabFontSize);
    final hitHeight = math.max(66.0, fontSize * 1.5 + 16);
    final barHeight = math.max(51.0, fontSize * 1.5 + 8);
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
                  child: _buildTabBar(context, ios, hitHeight, barHeight),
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
    double hitHeight,
    double barHeight,
  ) {
    final colors = Theme.of(context).colorScheme;
    const radius = 32.0;
    const rounded = BorderRadius.all(Radius.circular(radius));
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
            tabAlignment: TabAlignment.fill,
            padding: const EdgeInsets.only(left: 2, right: 48),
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
                child: const Tooltip(
                  message: '探索',
                  child: Icon(Icons.explore_outlined, size: 22),
                ),
              ),
              for (final tab in _tabs)
                Tab(
                  height: hitHeight,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(tab.label, maxLines: 1),
                    ),
                  ),
                ),
            ],
          ),
        ),
        Positioned(
          right: 0,
          child: ListenableBuilder(
            listenable: _feed,
            builder: (context, _) => IconButton(
              tooltip: '浏览推荐筛选',
              onPressed: _showBrowseFilter,
              icon: Icon(
                Icons.tune_rounded,
                color: _feed.browseFilter == defaultRecommendBrowseFilter
                    ? colors.onSurfaceVariant
                    : colors.primary,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWall(
    BuildContext context,
    RecommendFeedTab tab,
    double bottomInset,
  ) {
    return Obx(() {
      final app = Get.find<AppService>();
      final revision = app.recommendSessionRevision.value;
      if (_statusRevision != revision) {
        _statusRevision = revision;
        _libraryResults.clear();
        _subscriptionRequests.clear();
        for (final state in _pagination.values) {
          state.unchangedBatches = 0;
          state.previousVisibleCount = null;
        }
      }
      final filter = _feed.browseFilter;
      final mayLoadStatus = _visible && tab == _tab;
      final service =
          app.hasRecommendSession &&
              (filter.hideLibrary || filter.hideSubscribed)
          ? Get.find<SubscribeService>()
          : null;
      final items = <RecommendApiItem>[];
      var checkingLibrary = false;
      for (final item in _feed.itemsFor(tab)) {
        final rating = item.vote_average;
        if (filter.minimumRating > 0 &&
            (rating == null ||
                !rating.isFinite ||
                rating < filter.minimumRating)) {
          continue;
        }
        if (service != null && filter.hideSubscribed) {
          final key = item.subscription;
          if (key.mediaKey.isNotEmpty) {
            if (mayLoadStatus && _subscriptionRequests.add(key)) {
              service.prefetchSubscribeStatus(key);
            }
            if (service.subscribeStatusRx(key).value?.id != null) continue;
          }
        }
        if (service != null && filter.hideLibrary) {
          final query = item.posterLibraryQuery;
          if (query != null) {
            if (mayLoadStatus && !_libraryResults.containsKey(query)) {
              _libraryResults[query] = null;
              bool isCurrent() =>
                  mounted && app.recommendSessionRevision.value == revision;
              unawaited(
                service.posterLibrary.lookup(query, revision, isCurrent).then((
                  exists,
                ) {
                  if (isCurrent() && _libraryResults.containsKey(query)) {
                    setState(() => _libraryResults[query] = exists);
                  }
                }),
              );
            }
            final exists = _libraryResults[query];
            if (exists == null) checkingLibrary = true;
            if (exists != false) continue;
          }
        }
        items.add(item);
      }
      return _buildFilteredWall(
        context,
        tab,
        bottomInset,
        items,
        checkingLibrary,
      );
    });
  }

  Widget _buildFilteredWall(
    BuildContext context,
    RecommendFeedTab tab,
    double bottomInset,
    List<RecommendApiItem> items,
    bool checkingLibrary,
  ) {
    final paging = _pagination[tab]!;
    final loading = _feed.loadingFor(tab);
    final error = _feed.errorFor(tab);
    final hasMore = _feed.hasMoreFor(tab);
    paging.checkingLibrary = checkingLibrary;
    if (!loading && !checkingLibrary && paging.previousVisibleCount != null) {
      paging.unchangedBatches = items.length > paging.previousVisibleCount!
          ? 0
          : paging.unchangedBatches + 1;
      paging.previousVisibleCount = null;
    }
    paging.visibleCount = items.length;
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
                        child: loading || checkingLibrary
                            ? const CircularProgressIndicator.adaptive()
                            : error != null
                            ? _RetryNotice(message: error, onRetry: retry)
                            : hasMore && paging.paused
                            ? TextButton(
                                onPressed: retry,
                                child: const Text('上滑继续浏览'),
                              )
                            : Text(
                                _feed.browseFilter ==
                                        defaultRecommendBrowseFilter
                                    ? '暂无推荐内容'
                                    : '没有符合筛选的作品',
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
                          key: ObjectKey(item),
                          item: item,
                          showPosterStatus: tab == _tab && _onTab,
                          nativeContextMenu: true,
                          cardHeight: cardHeight,
                          cardRadius: 14,
                          onTap: () => _openDetail(item),
                          onHide: _feed.canHide(tab, item)
                              ? () => _hide(tab, item)
                              : null,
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
                        child: loading || checkingLibrary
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
  int unchangedBatches = 0;
  int visibleCount = 0;
  int? previousVisibleCount;
  bool checkingLibrary = false;
  bool approachingEnd = false;
  bool scheduled = false;

  // 筛选和去重后连续没有新海报时，等用户下一次前向滚动再读取。
  bool get paused => unchangedBatches >= 2;
}

class _BrowseFilterSheet extends StatefulWidget {
  const _BrowseFilterSheet({required this.initialFilter});

  final RecommendBrowseFilter initialFilter;

  @override
  State<_BrowseFilterSheet> createState() => _BrowseFilterSheetState();
}

class _BrowseFilterSheetState extends State<_BrowseFilterSheet> {
  late var _hideLibrary = widget.initialFilter.hideLibrary;
  late var _hideSubscribed = widget.initialFilter.hideSubscribed;
  late var _minimumRating = widget.initialFilter.minimumRating;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SwitchListTile.adaptive(
            title: const Text('过滤已入库'),
            value: _hideLibrary,
            onChanged: (value) => setState(() => _hideLibrary = value),
          ),
          SwitchListTile.adaptive(
            title: const Text('过滤已订阅'),
            value: _hideSubscribed,
            onChanged: (value) => setState(() => _hideSubscribed = value),
          ),
          ListTile(
            title: Text(
              _minimumRating == 0
                  ? '最低评分 · 不限'
                  : '最低评分 · ${_minimumRating.toStringAsFixed(1)}',
            ),
            subtitle: Slider(
              value: _minimumRating,
              max: 10,
              divisions: 100,
              label: _minimumRating.toStringAsFixed(1),
              onChanged: (value) => setState(() => _minimumRating = value),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.pop<RecommendBrowseFilter>(context, (
              hideLibrary: _hideLibrary,
              hideSubscribed: _hideSubscribed,
              minimumRating: _minimumRating,
            )),
            child: const Text('应用'),
          ),
        ],
      ),
    ),
  );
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
