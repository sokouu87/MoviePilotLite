import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/modules/search/controllers/search_controller.dart';
import 'package:moviepilot_mobile/modules/search_result/controllers/search_result_controller.dart';
import 'package:moviepilot_mobile/modules/search_result/models/search_result_models.dart';
import 'package:moviepilot_mobile/modules/search_result/widgets/search_result_bottom_bar.dart';
import 'package:moviepilot_mobile/modules/search_result/widgets/search_result_filter_sheet.dart'
    show SearchResultFilterSectionConfig, SearchResultFilterSheet;
import 'package:moviepilot_mobile/modules/search_result/widgets/search_result_torrent_item.dart';
import 'package:moviepilot_mobile/theme/app_theme.dart';
import 'package:moviepilot_mobile/utils/image_util.dart';
import 'package:moviepilot_mobile/widgets/cached_image.dart';
import 'package:skeletonizer/skeletonizer.dart';

class SearchMediaResultPage extends GetView<SearchMediaController> {
  const SearchMediaResultPage({super.key});

  static const double _horizontalPadding = 16;
  static const double _cardSpacing = 12;
  static const int _skeletonCardCount = 4;
  static const double _immersiveHeaderHeight = 250;

  bool get immersive =>
      (controller.prefillBackdrop ?? '').trim().isNotEmpty &&
      (controller.prefillTitle ?? '').trim().isNotEmpty;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: immersive ? AppTheme.darkBackgroundColor : null,
      appBar: immersive ? null : _buildNavigationBar(context),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      floatingActionButton: _buildFloatingBar(context),
      body: _buildBody(context, immersive: immersive),
    );
  }

  /// 构建 SSE 进度指示器
  Widget _buildProgressIndicator(BuildContext context) {
    return Obx(() {
      if (!controller.isProgressActive.value) {
        return const SizedBox.shrink();
      }

      final color = _getProgressColor(controller.progressStatus.value);
      return Column(
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween<double>(
              begin: 0,
              end: controller.searchProgress.value,
            ),
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeInOut,
            builder: (context, value, child) {
              return LinearProgressIndicator(
                value: value > 0 ? value : null,
                backgroundColor: Colors.grey.withValues(alpha: 0.2),
                valueColor: AlwaysStoppedAnimation<Color>(color),
                minHeight: 3,
              );
            },
          ),
          Expanded(
            child: Row(
              children: [
                SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(color),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    controller.progressMessage.value,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  controller.formattedProgress,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    });
  }

  /// 根据状态获取进度条颜色
  Color _getProgressColor(String status) {
    switch (status) {
      case 'completed':
        return Colors.green;
      case 'failed':
      case 'error':
        return Colors.red;
      case 'searching':
      default:
        return Colors.blue;
    }
  }

  Widget _buildBody(BuildContext context, {required bool immersive}) {
    return Obx(() {
      if (controller.isClosed) return const SizedBox.shrink();
      final items = controller.visibleItems;
      final isLoading = controller.isLoading.value;
      final errorText = controller.errorText.value;

      final showSkeleton = isLoading && controller.items.isEmpty;
      final showEmpty = errorText == null &&
          !isLoading &&
          !controller.isProgressActive.value &&
          controller.visibleItems.isEmpty;
      return CustomScrollView(
        slivers: [
          CupertinoSliverRefreshControl(
            onRefresh: controller.performSearch,
          ),
          if (immersive) _buildImmersiveHeader(context),
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          if (errorText != null)
            SliverToBoxAdapter(
              child: _buildErrorState(context, errorText, immersive: immersive),
            )
          else if (showEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _buildEmptyState(context, immersive: immersive),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(
                horizontal: _horizontalPadding,
              ),
              sliver: Skeletonizer.sliver(
                enabled: showSkeleton,
                child: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => Padding(
                      padding: const EdgeInsets.only(bottom: _cardSpacing),
                      child: _buildListCard(context, items[index]),
                    ),
                    childCount: items.length,
                  ),
                ),
              ),
            ),

          if (!showEmpty)
            SliverToBoxAdapter(
              child: SizedBox(
                height: immersive
                    ? SearchResultBottomBar.height + 32
                    : _bottomSpacer(context),
              ),
            ),
        ],
      );
    });
  }

  SliverAppBar _buildImmersiveHeader(BuildContext context) {
    final backdrop = (controller.prefillBackdrop ?? '').trim();
    return SliverAppBar(
      pinned: true,
      toolbarHeight: 48,
      titleSpacing: 0,
      title: _buildSearchMetaChips(AppTheme.darkTheme.colorScheme),
      expandedHeight: _immersiveHeaderHeight,
      backgroundColor: Colors.transparent,
      leading: IconButton(
        icon: const Icon(Icons.arrow_back, color: Colors.white),
        onPressed: Get.back,
      ),
      flexibleSpace: FlexibleSpaceBar(
        background: Stack(
          fit: StackFit.expand,
          children: [
            CachedImage(
              imageUrl: ImageUtil.convertCacheImageUrl(backdrop),
              fit: BoxFit.cover,
            ),
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black54,
                    Colors.transparent,
                    AppTheme.darkBackgroundColor,
                  ],
                  stops: [0.0, 0.55, 1.0],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFloatingBar(BuildContext context) => Obx(
    () => SearchResultBottomBar(
      keyword: controller.keyword.value,
      onKeywordChanged: controller.updateKeyword,
      hasFilters: controller.hasActiveFilters,
      onFilter: () => _openFilterSheet(context),
      sortKey: controller.sortKey.value,
      sortDirection: controller.sortDirection.value,
      onSortKeyChanged: controller.updateSortKey,
      onToggleSortDirection: controller.toggleSortDirection,
      progress: controller.isProgressActive.value
          ? _buildProgressIndicator(context)
          : null,
    ),
  );

  AppBar _buildNavigationBar(BuildContext context) {
    return AppBar(
      toolbarHeight: 48,
      titleSpacing: 0,
      centerTitle: false,
      title: _buildSearchMetaChips(Theme.of(context).colorScheme),
    );
  }

  Widget _buildSearchMetaChips(ColorScheme colors) {
    final title = (controller.prefillTitle ?? controller.searchText.value).trim();
    final media = title.isEmpty ? controller.mediaSearchKey : title;
    final type = switch (controller.mtype) {
      'movie' => '电影',
      'tv' => '剧集',
      _ => controller.mtype,
    };
    final labels = [
      media.isEmpty ? '媒体' : '媒体 $media',
      controller.area == 'title' ? '标题' : 'IMDB',
      controller.sites.isEmpty ? '未选站点' : '站点 ${controller.sites.length} 个',
      type.isEmpty ? '类型' : '类型 $type',
      if (controller.year.isNotEmpty) '年份 ${controller.year}',
      if (controller.season case final season? when season.isNotEmpty)
        '第 $season 季',
    ];
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(right: 8),
        child: Row(
          spacing: 4,
          children: [
            for (final (index, label) in labels.indexed)
              Tooltip(
                message: label,
                excludeFromSemantics: true,
                child: Container(
                  constraints: BoxConstraints(
                    maxWidth: index == 0
                        ? (constraints.maxWidth * .34).clamp(64.0, 160.0)
                        : double.infinity,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                      color: colors.onSurface,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildListCard(BuildContext context, SearchResultItem item) {
    return SearchResultTorrentItem(item: item, immersive: immersive);
  }

  Widget _buildErrorState(
    BuildContext context,
    String message, {
    required bool immersive,
  }) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Text(
            message,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: immersive ? Colors.white70 : null,
            ),
          ),
          const SizedBox(height: 12),
          ElevatedButton(
            onPressed: controller.performSearch,
            child: const Text('重试'),
          ),
        ],
      ),
    );
  }

  static const Map<SearchResultFilterType, String> _filterSectionTitles = {
    SearchResultFilterType.site: '站点',
    SearchResultFilterType.season: '季',
    SearchResultFilterType.promotion: '促销状态',
    SearchResultFilterType.videoEncode: '视频编码',
    SearchResultFilterType.quality: '质量',
    SearchResultFilterType.resolution: '分辨率',
    SearchResultFilterType.team: '制作组',
  };

  List<SearchResultFilterSectionConfig> _buildFilterSections() {
    return [
      SearchResultFilterSectionConfig(
        filterType: SearchResultFilterType.site,
        title: _filterSectionTitles[SearchResultFilterType.site]!,
        options: controller.availableSites,
        selected: controller.selectedSites.toSet(),
        onToggle: (v) =>
            controller.toggleFilter(SearchResultFilterType.site, v),
      ),
      SearchResultFilterSectionConfig(
        filterType: SearchResultFilterType.season,
        title: _filterSectionTitles[SearchResultFilterType.season]!,
        options: controller.availableSeasons,
        selected: controller.selectedSeasons.toSet(),
        onToggle: (v) =>
            controller.toggleFilter(SearchResultFilterType.season, v),
      ),
      SearchResultFilterSectionConfig(
        filterType: SearchResultFilterType.promotion,
        title: _filterSectionTitles[SearchResultFilterType.promotion]!,
        options: controller.availablePromotions,
        selected: controller.selectedPromotions.toSet(),
        onToggle: (v) =>
            controller.toggleFilter(SearchResultFilterType.promotion, v),
      ),
      SearchResultFilterSectionConfig(
        filterType: SearchResultFilterType.videoEncode,
        title: _filterSectionTitles[SearchResultFilterType.videoEncode]!,
        options: controller.availableVideoEncodes,
        selected: controller.selectedVideoEncodes.toSet(),
        onToggle: (v) =>
            controller.toggleFilter(SearchResultFilterType.videoEncode, v),
      ),
      SearchResultFilterSectionConfig(
        filterType: SearchResultFilterType.quality,
        title: _filterSectionTitles[SearchResultFilterType.quality]!,
        options: controller.availableQualities,
        selected: controller.selectedQualities.toSet(),
        onToggle: (v) =>
            controller.toggleFilter(SearchResultFilterType.quality, v),
      ),
      SearchResultFilterSectionConfig(
        filterType: SearchResultFilterType.resolution,
        title: _filterSectionTitles[SearchResultFilterType.resolution]!,
        options: controller.availableResolutions,
        selected: controller.selectedResolutions.toSet(),
        onToggle: (v) =>
            controller.toggleFilter(SearchResultFilterType.resolution, v),
      ),
      SearchResultFilterSectionConfig(
        filterType: SearchResultFilterType.team,
        title: _filterSectionTitles[SearchResultFilterType.team]!,
        options: controller.availableTeams,
        selected: controller.selectedTeams.toSet(),
        onToggle: (v) =>
            controller.toggleFilter(SearchResultFilterType.team, v),
      ),
    ];
  }

  Widget _buildEmptyState(BuildContext context, {required bool immersive}) {
    final filteredOut = controller.items.isNotEmpty;
    final textColor =
        immersive ? Colors.white70 : Theme.of(context).colorScheme.onSurface;
    final subColor = immersive
        ? Colors.white54
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              filteredOut
                  ? Icons.filter_alt_off_outlined
                  : Icons.search_off_rounded,
              size: 40,
              color: subColor.withOpacity(0.6),
            ),
            const SizedBox(height: 12),
            Text(
              filteredOut ? '筛选后没有匹配的资源' : '没有搜索到相关资源',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: textColor,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              filteredOut ? '试试放宽或清空筛选条件' : '换个关键词,或调整站点范围后重新搜索',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: subColor,
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: controller.performSearch,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('重新搜索'),
            ),
          ],
        ),
      ),
    );
  }

  double _bottomSpacer(BuildContext context) {
    return MediaQuery.of(context).padding.bottom + 70;
  }

  Future<void> _openFilterSheet(
    BuildContext context, [
    SearchResultFilterType? filterMode,
  ]) {
    final sheetTitle = '筛选';
    final clearLabel = '清空';
    return showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return SizedBox(
          height: MediaQuery.of(sheetContext).size.height * 0.78,
          child: Obx(
            () => SearchResultFilterSheet(
              title: sheetTitle,
              clearLabel: clearLabel,
              onClear: controller.clearFilters,
              sections: _buildFilterSections(),
              filterMode: filterMode,
            ),
          ),
        );
      },
    );
  }
}
