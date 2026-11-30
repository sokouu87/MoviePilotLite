import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/modules/subscribe/widgets/release_calendar_preview.dart';
import 'package:moviepilot_mobile/modules/dashboard/widgets/dashboard_widget_styles.dart';
import 'package:moviepilot_mobile/modules/multifunction/controllers/multifunction_controller.dart';
import 'package:moviepilot_mobile/widgets/app_glass_card.dart';
import 'package:moviepilot_mobile/widgets/cached_image.dart';
import 'package:moviepilot_mobile/widgets/dashboard_scaffold.dart';

class MultifunctionPage extends GetView<MultifunctionController> {
  const MultifunctionPage({super.key, this.scrollController});

  final ScrollController? scrollController;

  DashboardPaletteData get _palette =>
      DashboardPalette.of(Get.context ?? Get.overlayContext!);

  bool get _isDark => _palette.isDark;
  Color get _surfaceHighest => _palette.surfaceAlt;
  Color get _outlineSoft => _palette.tileBorder;
  Color get _textPrimary => _palette.titleText;
  Color get _textSecondary => _palette.bodyText;
  Color get _textMuted => _palette.mutedText;
  Color get _primary => _palette.primary;
  Color get _primaryStrong => _palette.primary;
  Color get _secondary => _palette.coolAccent;
  Color get _secondaryStrong => _palette.warmAccent;
  Color get _error => _palette.warningAccent;

  @override
  Widget build(BuildContext context) {
    return DashboardScaffold(
      appBar: _buildNavigationBar(context),
      extendBodyBehindAppBar: false,
      body: Obx(() {
        final canSubscribe = controller.canAccessSubscribe;
        final canManage = controller.canAccessManage;
        // 读取当前订阅快照，使列表内延迟构建的卡片跟随刷新。
        final subscriptions = controller.subscribeInfo.value;
        final ready = controller.subscribeDataReady.value;
        final sites = controller.siteInfo.value;
        final sitesReady = controller.siteDataReady.value;
        return LayoutBuilder(
          builder: (context, constraints) {
            final pageWidth = constraints.maxWidth;
            final horizontalPadding = pageWidth >= 720 ? 24.0 : 20.0;
            final contentMaxWidth = pageWidth >= 1100 ? 1024.0 : 920.0;
            const topPadding = 12.0;

            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: contentMaxWidth),
                child: RefreshIndicator(
                  onRefresh: () => controller.refreshDashboard(force: true),
                  color: _primaryStrong,
                  backgroundColor: _surfaceHighest,
                  child: ListView(
                    controller: scrollController,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      horizontalPadding,
                      topPadding,
                      horizontalPadding,
                      104,
                    ),
                    children: [
                      if (canSubscribe) ...[
                        const ReleaseCalendarPreview(),
                        const SizedBox(height: 24),
                        _buildSubscriptionSection(
                          pageWidth: pageWidth,
                          info: subscriptions,
                          ready: ready,
                        ),
                        const SizedBox(height: 24),
                      ],
                      if (canManage) _buildSitesSection(sites, sitesReady),
                      if (!canSubscribe && !canManage)
                        const Center(child: Text('当前账号没有订阅或站点管理权限')),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      }),
    );
  }

  PreferredSizeWidget _buildNavigationBar(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return AppBar(
      backgroundColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      automaticallyImplyLeading: false,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
      ),
      titleSpacing: 20,
      title: Row(
        children: [
          Text(
            '更多',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: _textPrimary,
            ),
          ),
          const SizedBox(width: 10),
          Obx(() {
            final online =
                controller.subscribeDataReady.value ||
                controller.siteDataReady.value;
            final statusColor = online
                ? const Color(0xFF10B981)
                : const Color(0xFFF59E0B);
            return Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: statusColor.withValues(alpha: _isDark ? 0.16 : 0.1),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: statusColor,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    online ? '已连接' : '连接中',
                    style: TextStyle(
                      color: statusColor,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
      centerTitle: false,
      actions: [
        Semantics(
          button: true,
          label: '设置',
          child: SizedBox(
            width: 44,
            height: 44,
            child: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => Get.toNamed('/settings'),
              child: Icon(CupertinoIcons.settings, size: 20, color: _textMuted),
            ),
          ),
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  Widget _sectionHeader({
    required String title,
    IconData? icon,
    Color? accent,
    String? trailing,
    VoidCallback? onTap,
    Widget? trailingWidget,
  }) {
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 36),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: _textSecondary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
                height: 1.2,
              ),
            ),
          ),
          if (trailingWidget != null) trailingWidget,
          if (trailing != null && trailingWidget == null) ...[
            Text(
              trailing,
              style: TextStyle(
                color: _textMuted,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 2),
              Icon(CupertinoIcons.chevron_forward, size: 14, color: _textMuted),
            ],
          ],
          if (trailing == null && trailingWidget == null && onTap != null)
            Icon(CupertinoIcons.chevron_forward, size: 14, color: _textMuted),
        ],
      ),
    );

    if (onTap == null) return content;
    return Semantics(
      button: true,
      label: trailing == null ? title : '$title，$trailing',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: content,
      ),
    );
  }

  Widget _buildSubscriptionSection({
    required double pageWidth,
    required SubscribeDashboardInfo info,
    required bool ready,
  }) {
    final moviePosters = _postersForRoute('/subscribe-movie');
    final tvPosters = _postersForRoute('/subscribe-tv');
    final useColumns = pageWidth >= 700;

    final movieCard = _subscriptionCategoryCard(
      title: '电影订阅',
      count: info.movieCount,
      accent: _primaryStrong,
      posters: moviePosters,
      icon: Icons.movie_filter_rounded,
      unit: '部',
      onTap: () => controller.handleRouteTap('/subscribe-movie'),
    );
    final tvCard = _subscriptionCategoryCard(
      title: '剧集订阅',
      count: info.tvCount,
      accent: _secondaryStrong,
      posters: tvPosters,
      icon: Icons.live_tv_rounded,
      unit: '部',
      onTap: () => controller.handleRouteTap('/subscribe-tv'),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(
          title: '订阅',
          icon: CupertinoIcons.star_fill,
          accent: _primary,
          trailing: ready ? '共 ${info.movieCount + info.tvCount} 个' : null,
          onTap: ready ? () => Get.toNamed('/subscribe-calendar') : null,
          trailingWidget: !ready
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      CupertinoIcons.exclamationmark_circle,
                      size: 14,
                      color: _textMuted,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      '数据暂不可用',
                      style: TextStyle(
                        color: _textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                )
              : null,
        ),
        const SizedBox(height: 8),
        if (useColumns)
          Row(
            children: [
              Expanded(child: movieCard),
              const SizedBox(width: 12),
              Expanded(child: tvCard),
            ],
          )
        else
          Column(children: [movieCard, const SizedBox(height: 12), tvCard]),
      ],
    );
  }

  Widget _subscriptionCategoryCard({
    required String title,
    required int count,
    required Color accent,
    required List<String> posters,
    required IconData icon,
    required String unit,
    VoidCallback? onTap,
  }) {
    final backdrop = posters.isNotEmpty ? posters.first.trim() : '';
    final fanPosters = posters.length > 1
        ? posters.sublist(1, posters.length.clamp(2, 4)).toList()
        : <String>[];
    return Semantics(
      button: onTap != null,
      label: '$title，共 $count $unit',
      child: AppGlassCard(
        onTap: onTap,
        padding: EdgeInsets.zero,
        borderRadius: 24,
        accentColor: accent,
        child: SizedBox(
          height: 132,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(23),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (backdrop.isNotEmpty)
                  CachedImage(imageUrl: backdrop, fit: BoxFit.cover)
                else
                  _buildSubscriptionPlaceholder(accent: accent, icon: icon),
                Positioned.fill(child: _buildCardScrim()),
                Positioned(
                  top: 12,
                  right: 12,
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.black.withValues(alpha: 0.32),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: const Icon(
                      Icons.arrow_forward_rounded,
                      size: 15,
                      color: Colors.white,
                    ),
                  ),
                ),
                if (fanPosters.isNotEmpty)
                  Positioned(
                    right: 14,
                    bottom: 14,
                    child: _buildMiniPosterFan(fanPosters),
                  ),
                Positioned(
                  left: 16,
                  right: fanPosters.isNotEmpty ? 118 : 16,
                  bottom: 14,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          shadows: [
                            Shadow(
                              color: Colors.black54,
                              blurRadius: 8,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 5),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '$count',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              height: 1,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                              shadows: [
                                Shadow(
                                  color: Colors.black45,
                                  blurRadius: 8,
                                  offset: Offset(0, 2),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 2),
                            child: Text(
                              unit,
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.72),
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 底部渐变遮罩：压暗封面以承载白色文字
  Widget _buildCardScrim() {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.08),
            Colors.black.withValues(alpha: 0.16),
            Colors.black.withValues(alpha: 0.68),
          ],
          stops: const [0, 0.42, 1],
        ),
      ),
    );
  }

  /// 次要封面扇形堆叠（最多两张）
  Widget _buildMiniPosterFan(List<String> posters) {
    const angles = [-0.16, 0.16];
    final children = <Widget>[];
    for (var i = 0; i < posters.length; i++) {
      children.add(
        Positioned(
          left: i * 22.0,
          child: Transform.rotate(
            angle: angles[i % 2],
            child: Container(
              width: 44,
              height: 66,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: _isDark
                      ? Colors.white.withValues(alpha: 0.2)
                      : Colors.white.withValues(alpha: 0.9),
                  width: 1.1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.28),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              clipBehavior: Clip.antiAlias,
              child: CachedImage(imageUrl: posters[i], fit: BoxFit.cover),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      width: 44 + (posters.length > 1 ? 22.0 : 0),
      height: 72,
      child: Stack(children: children.reversed.toList()),
    );
  }

  /// 无封面时的占位背景：品类主色渐变 + 扇形铺排的图标封面
  Widget _buildSubscriptionPlaceholder({
    required Color accent,
    required IconData icon,
  }) {
    final placeholders = [
      (angle: -0.21, left: 6.0, top: 22.0),
      (angle: 0.0, left: 26.0, top: 16.0),
      (angle: 0.21, left: 46.0, top: 22.0),
    ];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            accent.withValues(alpha: _isDark ? 0.4 : 0.32),
            _surfaceHighest.withValues(alpha: _isDark ? 0.86 : 0.92),
          ],
        ),
      ),
      child: Stack(
        children: [
          for (final tile in placeholders)
            Positioned(
              left: tile.left,
              top: tile.top,
              child: Transform.rotate(
                angle: tile.angle,
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: _surfaceHighest.withValues(
                      alpha: _isDark ? 0.82 : 0.92,
                    ),
                    border: Border.all(
                      color: _isDark
                          ? Colors.white.withValues(alpha: 0.14)
                          : Colors.white.withValues(alpha: 0.9),
                      width: 1.1,
                    ),
                  ),
                  child: Icon(
                    icon,
                    size: 22,
                    color: accent.withValues(alpha: _isDark ? 0.9 : 0.78),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSitesSection(SiteDashboardInfo info, bool ready) {
    final shareRate = info.totalDownload > 0
        ? (info.totalUpload / info.totalDownload).toStringAsFixed(2)
        : '—';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(
          title: '站点',
          icon: CupertinoIcons.globe,
          accent: _primary,
          trailing: ready ? '${info.siteCount} 个站点在线' : null,
          onTap: () => controller.handleRouteTap('/site'),
        ),
        const SizedBox(height: 8),
        _glassCard(
          onTap: () => controller.handleRouteTap('/site'),
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _siteRow(
                icon: Icons.dns_rounded,
                iconColor: _primary,
                title: '站点数量',
                subtitle: '当前已接入并启用的站点',
                value: '${info.siteCount} 个',
                valueColor: _textPrimary,
                showDivider: true,
              ),
              _siteRow(
                icon: Icons.north_east_rounded,
                iconColor: _primaryStrong,
                title: '累计上传',
                subtitle: '站点用户数据汇总流量',
                value: _shortSize(info.totalUpload),
                valueColor: _secondary,
                showDivider: true,
              ),
              _siteRow(
                icon: Icons.south_east_rounded,
                iconColor: _secondary,
                title: '累计下载',
                subtitle: '站点用户数据汇总流量',
                value: _shortSize(info.totalDownload),
                valueColor: _palette.successAccent,
                showDivider: true,
              ),
              _siteRow(
                icon: Icons.balance_rounded,
                iconColor: _palette.warmAccent,
                title: '平均分享率',
                subtitle: '上传与下载流量比值',
                value: shareRate,
                valueColor: _palette.warmAccent,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _siteRow({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required String value,
    required Color valueColor,
    bool showDivider = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        border: showDivider
            ? Border(bottom: BorderSide(color: _outlineSoft, width: 0.5))
            : null,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, size: 19, color: iconColor),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: _textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: iconColor == _error ? _error : _textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            value,
            style: TextStyle(
              color: valueColor,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _glassCard({
    required Widget child,
    VoidCallback? onTap,
    EdgeInsetsGeometry padding = const EdgeInsets.all(16),
  }) {
    return AppGlassCard(
      onTap: onTap,
      padding: padding,
      borderRadius: 24,
      surfaceAlpha: _isDark ? 0.52 : 0.78,
      borderAlpha: _isDark ? 0.10 : 0.28,
      child: child,
    );
  }

  List<String> _postersForRoute(String route) {
    return controller.subscribeInfo.value.posterItems
        .where((item) => item.route == route && item.poster.trim().isNotEmpty)
        .map((item) => controller.normalizePoster(item.poster))
        .where((poster) => poster.isNotEmpty)
        .take(3)
        .toList();
  }

  (String, String) _sizeParts(double value) {
    final units = ['B', 'KB', 'MB', 'GB', 'TB', 'PB'];
    var size = value;
    var unitIndex = 0;
    while (size >= 1024 && unitIndex < units.length - 1) {
      size /= 1024;
      unitIndex++;
    }
    final amount = size >= 100
        ? size.toStringAsFixed(0)
        : size.toStringAsFixed(1);
    return (amount, units[unitIndex]);
  }

  String _shortSize(double value) {
    final parts = _sizeParts(value);
    return '${parts.$1} ${parts.$2}';
  }
}
