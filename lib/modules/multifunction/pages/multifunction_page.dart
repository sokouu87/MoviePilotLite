import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/modules/multifunction/controllers/multifunction_controller.dart';
import 'package:moviepilot_mobile/modules/subscribe/pages/subscribe_calendar_page.dart';
import 'package:moviepilot_mobile/utils/size_formatter.dart';

class MultifunctionPage extends GetView<MultifunctionController> {
  const MultifunctionPage({
    super.key,
    this.scrollController,
    this.floatingBarInset = 0,
  });

  final ScrollController? scrollController;
  final double floatingBarInset;

  @override
  Widget build(BuildContext context) {
    final model = controller;
    final canShowSites = model.canAccessManage;
    final canShowSettings = model.canOpen('/settings');
    final options = canShowSites || canShowSettings
        ? IconButton(
            tooltip: '日历选项',
            icon: const Icon(CupertinoIcons.ellipsis_circle),
            onPressed: () => _showOptions(context, model),
          )
        : null;
    if (!model.canAccessSubscribe) {
      return Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('日历'),
          actions: [if (options != null) options],
        ),
        body: const Center(child: Text('当前账号没有订阅权限')),
      );
    }
    return SubscribeCalendarPage.tab(
      calendarController: model.calendar,
      scrollController: scrollController,
      bottomInset: floatingBarInset,
      onRefresh: () => model.refreshDashboard(force: true),
      subscriptionActions: Obx(() {
        final info = model.subscribeInfo.value;
        final ready = model.subscribeDataReady.value;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _CountButton(
              label: '电影订阅',
              icon: CupertinoIcons.film,
              count: ready ? info.movieCount : null,
              onTap: () => model.handleRouteTap('/subscribe-movie'),
            ),
            _CountButton(
              label: '剧集订阅',
              icon: CupertinoIcons.tv,
              count: ready ? info.tvCount : null,
              onTap: () => model.handleRouteTap('/subscribe-tv'),
            ),
          ],
        );
      }),
      overflowAction: options,
    );
  }

  void _showOptions(BuildContext context, MultifunctionController model) {
    if (model.canAccessManage) unawaited(model.refreshSites());
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) {
        void select(String route) {
          Navigator.of(sheetContext).pop();
          unawaited(model.handleRouteTap(route));
        }

        return SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (model.canAccessManage)
                Obx(() {
                  final sites = model.siteInfo.value;
                  final shareRatio = sites.totalDownload > 0
                      ? (sites.totalUpload / sites.totalDownload)
                            .toStringAsFixed(2)
                      : '—';
                  return ListTile(
                    leading: const Icon(CupertinoIcons.globe),
                    title: const Text('站点管理'),
                    subtitle: model.siteDataReady.value
                        ? Text(
                            '${sites.siteCount} 个站点 · 分享率 $shareRatio\n上传 ${SizeFormatter.formatSize(sites.totalUpload)} · 下载 ${SizeFormatter.formatSize(sites.totalDownload)}',
                          )
                        : null,
                    trailing: const Icon(
                      CupertinoIcons.chevron_forward,
                      size: 16,
                    ),
                    onTap: () => select('/site'),
                  );
                }),
              if (model.canOpen('/settings'))
                ListTile(
                  leading: const Icon(CupertinoIcons.settings),
                  title: const Text('设置'),
                  trailing: const Icon(
                    CupertinoIcons.chevron_forward,
                    size: 16,
                  ),
                  onTap: () => select('/settings'),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _CountButton extends StatelessWidget {
  const _CountButton({
    required this.label,
    required this.icon,
    required this.count,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final int? count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final value = count?.toString() ?? '—';
    final description = count == null ? '$label，数量暂不可用' : '$label，$value';
    return Semantics(
      button: true,
      label: description,
      onTap: onTap,
      child: ExcludeSemantics(
        child: Tooltip(
          message: label,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(22),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 19),
                    const SizedBox(width: 4),
                    Text(value, style: Theme.of(context).textTheme.labelLarge),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
