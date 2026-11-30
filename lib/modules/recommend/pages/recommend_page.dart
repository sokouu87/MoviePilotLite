import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/modules/subscribe/controllers/subscribe_service.dart';
import 'package:moviepilot_mobile/utils/toast_util.dart';
import 'package:moviepilot_mobile/widgets/load_more_footer.dart';

import '../controllers/recommend_api_item_ext.dart';
import '../controllers/recommend_controller.dart';
import '../models/recommend_api_item.dart';
import '../models/recommend_feed.dart';
import '../widgets/recommend_item_card.dart';

class RecommendPage extends StatefulWidget {
  const RecommendPage({super.key, this.scrollController, this.feed});

  final ScrollController? scrollController;
  final RecommendFeed? feed;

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
  static const _tabBarPadding = 8.0;

  final _wallStorage = PageStorageBucket();
  final _localScrollController = ScrollController();
  final _activatedTabs = <RecommendFeedTab>{};
  late final TabController _tabsController;
  late RecommendFeed _feed;
  RecommendFeedTab _tab = RecommendFeedTab.combined;
  bool _paginationScheduled = false;

  ScrollController get _wallController =>
      widget.scrollController ?? _localScrollController;

  @override
  void initState() {
    super.initState();
    _tabsController = TabController(length: _tabs.length, vsync: this);
    _feed = widget.feed ?? Get.find<RecommendController>().feed;
    _activateTab(_tab);
  }

  @override
  void didUpdateWidget(covariant RecommendPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.feed != oldWidget.feed) {
      _feed = widget.feed ?? Get.find<RecommendController>().feed;
      _activatedTabs.clear();
      _activateTab(_tab);
    }
  }

  @override
  void dispose() {
    _tabsController.dispose();
    _localScrollController.dispose();
    super.dispose();
  }

  void _activateTab(RecommendFeedTab tab) {
    if (_activatedTabs.add(tab)) {
      unawaited(_feed.ensureLoaded(tab));
    }
  }

  void _selectTab(int index) {
    final tab = _tabs[index];
    if (tab == _tab) return;
    if (_wallController.hasClients) {
      final position = _wallController.position;
      // 惯性滚动期间切换也要保存，常规滚动只在结束时写入 PageStorage。
      _wallStorage.writeState(position.context.storageContext, position.pixels);
    }
    setState(() => _tab = tab);
    _activateTab(tab);
  }

  bool _onWallScroll(RecommendFeedTab tab, ScrollNotification notification) {
    if (notification.depth != 0 ||
        notification is! ScrollUpdateNotification ||
        (notification.scrollDelta ?? 0) <= 0 ||
        notification.metrics.outOfRange ||
        notification.metrics.extentAfter > 280 ||
        _paginationScheduled ||
        !_canLoadMore(tab)) {
      return false;
    }

    final feed = _feed;
    _paginationScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _paginationScheduled = false;
      if (mounted && identical(_feed, feed) && _canLoadMore(tab)) {
        unawaited(feed.loadMore(tab));
      }
    });
    return false;
  }

  bool _canLoadMore(RecommendFeedTab tab) =>
      tab == _tab &&
      _feed.itemsFor(tab).isNotEmpty &&
      _feed.hasMoreFor(tab) &&
      !_feed.loadingFor(tab) &&
      _feed.errorFor(tab) == null;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final width =
        MediaQuery.sizeOf(context).width -
        MediaQuery.paddingOf(context).horizontal;
    final tabPadding = width < 350 ? 4.0 : 8.0;
    final fontSize = MediaQuery.textScalerOf(context).scale(_tabFontSize);
    final fullLabelsWidth = _tabs.fold<double>(
      2 * _tabBarPadding,
      (total, tab) =>
          total +
          math.max(
            kMinInteractiveDimension,
            tab.label.length * fontSize + 2 * tabPadding,
          ),
    );
    final compactLabels = width < fullLabelsWidth;
    final tabHeight = math.max(kMinInteractiveDimension, fontSize * 1.5 + 16);
    final tabBar = TabBar(
      controller: _tabsController,
      onTap: _selectTab,
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      padding: const EdgeInsets.symmetric(horizontal: _tabBarPadding),
      labelPadding: EdgeInsets.symmetric(horizontal: tabPadding),
      labelColor: colorScheme.primary,
      unselectedLabelColor: colorScheme.onSurfaceVariant,
      labelStyle: const TextStyle(
        fontSize: _tabFontSize,
        fontWeight: FontWeight.w700,
      ),
      unselectedLabelStyle: const TextStyle(
        fontSize: _tabFontSize,
        fontWeight: FontWeight.w500,
      ),
      indicatorColor: colorScheme.primary,
      indicatorSize: TabBarIndicatorSize.label,
      tabs: [
        for (final tab in _tabs)
          Tab(
            height: tabHeight,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: kMinInteractiveDimension - 2 * tabPadding,
              ),
              child: Text(
                compactLabels ? _compactTabLabel(tab) : tab.label,
                semanticsLabel: tab.label,
                textAlign: TextAlign.center,
                maxLines: 1,
              ),
            ),
          ),
      ],
    );
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 0,
        bottom: PreferredSize(
          preferredSize: tabBar.preferredSize,
          child: SafeArea(top: false, bottom: false, child: tabBar),
        ),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: PageStorage(
          bucket: _wallStorage,
          child: ListenableBuilder(
            listenable: _feed,
            builder: (context, _) => _buildWall(context, _tab),
          ),
        ),
      ),
    );
  }

  String _compactTabLabel(RecommendFeedTab tab) => switch (tab) {
    RecommendFeedTab.animation => '豆瓣动漫',
    RecommendFeedTab.domestic => '国产剧榜',
    _ => tab.label,
  };

  Widget _buildWall(BuildContext context, RecommendFeedTab tab) {
    final items = _feed.itemsFor(tab);
    final loading = _feed.loadingFor(tab);
    final error = _feed.errorFor(tab);
    final hasMore = _feed.hasMoreFor(tab);
    final bottomInset = math.max(
      MediaQuery.paddingOf(context).bottom,
      MediaQuery.viewPaddingOf(context).bottom +
          (widget.scrollController == null ? 0 : 74),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width < _tabletWidth ? 2 : (width ~/ 200).clamp(3, 8);
        final sidePadding = width < _tabletWidth ? 12.0 : 20.0;
        final cardWidth =
            (width - 2 * sidePadding - (columns - 1) * _gridSpacing) / columns;

        return RefreshIndicator.adaptive(
          key: ValueKey(tab),
          onRefresh: () => _feed.refresh(tab),
          child: NotificationListener<ScrollNotification>(
            onNotification: (notification) => _onWallScroll(tab, notification),
            child: CustomScrollView(
              key: PageStorageKey(tab),
              controller: _wallController,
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
                            ? _RetryNotice(
                                message: error,
                                onRetry: () => _feed.refresh(tab),
                              )
                            : Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text('暂无推荐内容'),
                                  if (hasMore)
                                    TextButton(
                                      onPressed: () => _feed.loadMore(tab),
                                      child: const Text('加载更多'),
                                    ),
                                ],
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
                        if (mediaKey.isNotEmpty) {
                          Get.find<SubscribeService>().prefetchSubscribeStatus(
                            mediaKey,
                            season: item.season,
                            title: item.title,
                          );
                        }
                        return RecommendItemCard(
                          item: item,
                          cardHeight: cardWidth / _posterAspectRatio,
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
                      child: !loading && error != null
                          ? _RetryNotice(
                              message: error,
                              onRetry: () => hasMore
                                  ? _feed.loadMore(tab)
                                  : _feed.refresh(tab),
                            )
                          : LoadMoreFooter(
                              hasMore: hasMore,
                              isLoading: loading,
                              onLoadMore: () => _feed.loadMore(tab),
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
