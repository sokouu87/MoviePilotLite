import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/gen/assets.gen.dart';
import 'package:moviepilot_mobile/modules/dashboard/controllers/dashboard_tools.dart';
import 'package:moviepilot_mobile/modules/dashboard/widgets/dashboard_widget_styles.dart';
import 'package:moviepilot_mobile/modules/dynamic_form/utils/vuetify_mappings.dart';
import 'package:moviepilot_mobile/modules/multifunction/models/multifunction_models.dart';
import 'package:moviepilot_mobile/utils/size_formatter.dart';
import 'package:moviepilot_mobile/widgets/app_glass_card.dart';

class DashboardToolSection extends StatelessWidget {
  const DashboardToolSection({
    super.key,
    required this.tool,
    required this.controller,
  });
  final DashboardTool tool;
  final DashboardTools controller;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 32),
      child: LayoutBuilder(
        builder: (context, constraints) => Obx(() {
          final width = constraints.maxWidth;
          switch (tool) {
            case DashboardTool.downloader:
              return _buildDownloaderSection(pageWidth: width);
            case DashboardTool.plugins:
              return _buildPluginSidebarSection(
                pageWidth: width,
                items: controller.sidebarNavItems.toList(),
                textScaler: MediaQuery.textScalerOf(context),
              );
            case DashboardTool.utilities:
              return _buildUtilitiesSection(
                modules: controller.utilities,
                userCount: controller.userCount.value,
              );
            case DashboardTool.sites:
              return _buildSiteSection(controller.siteInfo);
          }
        }),
      ),
    );
  }

  DashboardPaletteData get _palette =>
      DashboardPalette.of(Get.context ?? Get.overlayContext!);

  bool get _isDark => _palette.isDark;
  Color get _surface => _palette.surface;
  Color get _surfaceHighest => _palette.surfaceAlt;
  Color get _outlineSoft => _palette.tileBorder;
  Color get _textPrimary => _palette.titleText;
  Color get _textSecondary => _palette.bodyText;
  Color get _textMuted => _palette.mutedText;
  Color get _primary => _palette.primary;
  Color get _secondary => _palette.coolAccent;

  Widget _buildSiteSection(SiteDashboardInfo? info) {
    final count = info?.siteCount;
    final upload = info?.totalUpload;
    final download = info?.totalDownload;
    final summary = [
      if (count != null) '$count 个站点',
      if (upload != null && download != null)
        '分享率 ${download > 0 ? (upload / download).toStringAsFixed(2) : '—'}',
    ].join(' · ');
    final lines = [
      if (summary.isNotEmpty) summary,
      if (upload != null && download != null)
        '上传 ${SizeFormatter.formatSize(upload)} · 下载 ${SizeFormatter.formatSize(download)}',
    ];
    return _glassCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(CupertinoIcons.globe, color: _primary),
        title: const Text('站点管理'),
        subtitle: Text(
          lines.isEmpty ? (info == null ? '—' : '统计暂不可用') : lines.join('\n'),
        ),
        trailing: Icon(
          CupertinoIcons.chevron_forward,
          size: 16,
          color: _textMuted,
        ),
        onTap: () => controller.openRoute('/site', DashboardTool.sites),
      ),
    );
  }

  Widget _sectionHeader({
    required String title,
    String? trailing,
    VoidCallback? onTap,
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
          if (trailing != null) ...[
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
          if (trailing == null && onTap != null)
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

  Widget _buildDownloaderSection({required double pageWidth}) {
    final info = controller.downloaderInfo.value;
    final clients = info.clients;
    final isCompact = pageWidth < 360;
    final ready = controller.downloaderDataReady.value;
    final failed = controller.downloaderLoadFailed.value;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(
          title: '下载器',
          trailing: ready
              ? '${clients.length} 个'
              : failed
              ? null
              : '加载中',
          onTap: controller.openDownloaderList,
        ),
        const SizedBox(height: 8),
        _glassCard(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _downloaderMetricCard(
                      icon: CupertinoIcons.arrow_down_circle_fill,
                      label: '下载',
                      value: _metricNumber(info.totalDownloadSpeed),
                      unit: _metricUnit(info.totalDownloadSpeed),
                      accent: _primary,
                      active: info.totalDownloadSpeed > 0,
                    ),
                  ),
                  SizedBox(width: isCompact ? 8 : 12),
                  Expanded(
                    child: _downloaderMetricCard(
                      icon: CupertinoIcons.arrow_up_circle_fill,
                      label: '上传',
                      value: _metricNumber(info.totalUploadSpeed),
                      unit: _metricUnit(info.totalUploadSpeed),
                      accent: _secondary,
                      active: info.totalUploadSpeed > 0,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (!ready && failed)
                Center(
                  child: TextButton(
                    onPressed: () => controller.refresh(
                      DashboardTool.downloader,
                      force: true,
                    ),
                    child: const Text('下载器读取失败，重试'),
                  ),
                )
              else if (!ready)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(child: CupertinoActivityIndicator()),
                )
              else if (clients.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: Text(
                      '暂无下载器，点击上方前往配置',
                      style: TextStyle(
                        color: _textMuted,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                )
              else
                for (var i = 0; i < clients.length; i++) ...[
                  if (i > 0) const SizedBox(height: 8),
                  _buildDownloaderClientRow(clients[i]),
                ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDownloaderClientRow(DownloaderClientInfo client) {
    final typeLabel = _downloaderTypeLabel(client.type);
    return Semantics(
      button: true,
      label:
          '${client.name}，${typeLabel.isEmpty ? '' : '$typeLabel，'}'
          '下载 ${_formatSpeedText(client.downloadSpeed)}，'
          '上传 ${_formatSpeedText(client.uploadSpeed)}',
      child: Material(
        color: _surfaceHighest.withValues(alpha: _isDark ? 0.34 : 0.72),
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => controller.openDownloaderClient(client),
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: _surface.withValues(alpha: _isDark ? 0.9 : 1),
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: _outlineSoft),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: _downloaderLogo(
                        client.type,
                      ).image(fit: BoxFit.contain),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          client.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          [
                            if (typeLabel.isNotEmpty) typeLabel,
                            '↓ ${_formatSpeedText(client.downloadSpeed)}',
                            '↑ ${_formatSpeedText(client.uploadSpeed)}',
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _textMuted,
                            fontSize: 12,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    CupertinoIcons.chevron_forward,
                    size: 16,
                    color: _textMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _downloaderTypeLabel(String type) {
    switch (type.toLowerCase()) {
      case 'qbittorrent':
        return 'qB';
      case 'transmission':
        return 'TR';
      default:
        return type.trim();
    }
  }

  AssetGenImage _downloaderLogo(String type) {
    return switch (type.toLowerCase()) {
      'qbittorrent' => Assets.images.logos.qbittorrent,
      'transmission' => Assets.images.logos.transmission,
      _ => Assets.images.logos.downloader,
    };
  }

  String _formatSpeedText(double value) {
    final parts = _sizeParts(value);
    return '${parts.$1} ${parts.$2}/s';
  }

  Widget _downloaderMetricCard({
    required IconData icon,
    required String label,
    required String value,
    required String unit,
    required Color accent,
    bool active = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: _isDark ? 0.10 : 0.06),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 5,
            runSpacing: 3,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 14, color: accent),
                  const SizedBox(width: 3),
                  Text(
                    label,
                    style: TextStyle(
                      color: _textMuted,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: (active ? const Color(0xFF10B981) : _textMuted)
                      .withValues(alpha: _isDark ? 0.16 : 0.1),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  active ? '传输中' : '空闲',
                  style: TextStyle(
                    color: active ? const Color(0xFF10B981) : _textMuted,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 4,
            children: [
              Text(
                value,
                style: TextStyle(
                  color: _textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  unit,
                  style: TextStyle(
                    color: _textMuted,
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPluginSidebarSection({
    required double pageWidth,
    required List<PluginSidebarNavItem> items,
    required TextScaler textScaler,
  }) {
    final crossAxisCount = pageWidth >= 960
        ? 4
        : pageWidth >= 640
        ? 3
        : 2;
    final cellWidth = (pageWidth - (crossAxisCount - 1) * 12) / crossAxisCount;
    final cardHeight = math.max(
      cellWidth / (pageWidth >= 640 ? 1.65 : 1.35),
      78 + textScaler.scale(15) * 1.5 + textScaler.scale(11) * 2.5,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(
          title: '插件中心',
          trailing: items.isEmpty ? null : '已启用 ${items.length} 个',
          onTap: () => controller.openRoute('/plugin', DashboardTool.plugins),
        ),
        if (items.isNotEmpty) ...[
          const SizedBox(height: 8),
          GridView.builder(
            padding: EdgeInsets.zero,
            itemCount: items.length,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: crossAxisCount,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              mainAxisExtent: cardHeight,
            ),
            itemBuilder: (_, index) =>
                _pluginSidebarCard(items[index], index: index),
          ),
        ],
      ],
    );
  }

  Widget _pluginSidebarCard(PluginSidebarNavItem item, {required int index}) {
    final accent = _sidebarAccent(item.section, index);
    final icon =
        VuetifyMappings.iconFromMdi(item.icon) ?? Icons.extension_outlined;
    final softAccent = _softUtilityAccent(accent);
    final iconBackground = _isDark
        ? accent.withValues(alpha: 0.14)
        : softAccent.withValues(alpha: 0.72);
    final arrowBackground = _surfaceHighest.withValues(
      alpha: _isDark ? 0.36 : 0.54,
    );
    final subtitle = _sidebarSectionLabel(item.section);

    return Semantics(
      button: true,
      label: '${item.title}，$subtitle',
      child: AppGlassCard(
        onTap: () => controller.handleSidebarNavTap(item),
        padding: const EdgeInsets.all(14),
        borderRadius: 24,
        accentColor: accent,
        surfaceAlpha: _isDark ? 0.54 : 0.70,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: iconBackground,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: accent.withValues(alpha: _isDark ? 0.08 : 0.14),
                      width: 0.5,
                    ),
                  ),
                  child: Icon(icon, size: 21, color: accent),
                ),
                const Spacer(),
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: arrowBackground,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.arrow_outward_rounded,
                    size: 15,
                    color: _textMuted,
                  ),
                ),
              ],
            ),
            const Spacer(),
            Text(
              item.title,
              style: TextStyle(
                color: _textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                color: _textMuted,
                fontSize: 11,
                fontWeight: FontWeight.w500,
                height: 1.25,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Color _sidebarAccent(String section, int index) {
    switch (section) {
      case 'organize':
        return _palette.warmAccent;
      case 'system':
        return _palette.coolAccent;
      default:
        return index.isEven ? _primary : _secondary;
    }
  }

  String _sidebarSectionLabel(String section) {
    switch (section) {
      case 'organize':
        return '整理插件';
      case 'system':
        return '系统插件';
      default:
        return '插件功能';
    }
  }

  Widget _buildUtilitiesSection({
    required List<MultifunctionItem> modules,
    required int? userCount,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader(title: '实用工具'),
        const SizedBox(height: 8),
        _glassCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var index = 0; index < modules.length; index++)
                _utilityRow(
                  module: modules[index],
                  userCount: userCount,
                  showDivider: index < modules.length - 1,
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _utilityRow({
    required MultifunctionItem module,
    required int? userCount,
    required bool showDivider,
  }) {
    final title = module.title;
    final meta = module.route == '/user-management' && userCount != null
        ? '$userCount 位用户'
        : '';
    final subtitle = module.subtitle;

    return Semantics(
      button: true,
      label: meta.isEmpty ? title : '$title，$meta',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () =>
              controller.openRoute(module.route, DashboardTool.utilities),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Container(
              decoration: BoxDecoration(
                border: showDivider
                    ? Border(
                        bottom: BorderSide(color: _outlineSoft, width: 0.5),
                      )
                    : null,
              ),
              padding: const EdgeInsets.fromLTRB(16, 11, 14, 11),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: module.accent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(module.icon, size: 19, color: module.accent),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.2,
                          ),
                        ),
                        if (subtitle.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _textMuted,
                              fontSize: 12,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (meta.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Text(
                      meta,
                      style: TextStyle(
                        color: _textMuted,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  Icon(
                    CupertinoIcons.chevron_forward,
                    size: 16,
                    color: _textMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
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

  String _metricNumber(double value) {
    final units = _sizeParts(value);
    return units.$1;
  }

  String _metricUnit(double value) {
    final units = _sizeParts(value);
    return '${units.$2}/s';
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

  Color _softUtilityAccent(Color accent) {
    if (_isDark) return accent;
    return Color.lerp(_surface, accent, 0.11) ?? accent.withValues(alpha: 0.11);
  }
}
