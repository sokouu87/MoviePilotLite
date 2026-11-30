import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/modules/multifunction/controllers/multifunction_controller.dart';
import 'package:moviepilot_mobile/modules/subscribe/pages/subscribe_calendar_page.dart';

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
    if (!model.canAccessSubscribe) {
      return Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('日历'),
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
            Flexible(
              child: _CountButton(
                label: '电影订阅',
                icon: CupertinoIcons.film,
                count: ready ? info.movieCount : null,
                onTap: () => model.handleRouteTap('/subscribe-movie'),
              ),
            ),
            Flexible(
              child: _CountButton(
                label: '剧集订阅',
                icon: CupertinoIcons.tv,
                count: ready ? info.tvCount : null,
                onTap: () => model.handleRouteTap('/subscribe-tv'),
              ),
            ),
          ],
        );
      }),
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
                    Icon(icon, size: 18),
                    const SizedBox(width: 3),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          value,
                          maxLines: 1,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ),
                    ),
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
