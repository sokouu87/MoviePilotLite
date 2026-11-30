import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/modules/subscribe/controllers/subscribe_calendar_controller.dart';
import 'package:moviepilot_mobile/modules/subscribe/models/subscribe_calendar_models.dart';
import 'package:moviepilot_mobile/modules/subscribe/widgets/release_calendar_card.dart';

class ReleaseCalendarPreview extends StatelessWidget {
  const ReleaseCalendarPreview({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = Get.isRegistered<SubscribeCalendarController>()
        ? Get.find<SubscribeCalendarController>()
        : Get.put(SubscribeCalendarController(loadOnReady: false));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => Get.toNamed('/subscribe-calendar'),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 9),
            child: Row(
              children: [
                Text(
                  '上映日历',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 5),
                const Icon(CupertinoIcons.chevron_right, size: 16),
              ],
            ),
          ),
        ),
        Obx(() {
          final days = groupCalendarReleases(
            controller.allItems,
            from: controller.today,
          );
          final nextDay = days.firstWhereOrNull((group) => group.date != null);
          final error = controller.errorText.value;
          final ready = controller.hasLoaded.value;
          if (nextDay == null) {
            return Align(
              alignment: AlignmentDirectional.centerStart,
              child: error != null
                  ? TextButton.icon(
                      onPressed: controller.load,
                      icon: const Icon(CupertinoIcons.refresh, size: 16),
                      label: Text(error),
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        ready ? '近期没有已排期的订阅' : '正在加载上映日历…',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),
            );
          }
          final first = nextDay.shows.first;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CalendarDayHeading(day: nextDay.date, compact: true),
              const SizedBox(height: 7),
              ReleaseCalendarCard(
                key: ValueKey((
                  nextDay.date,
                  first.first.subscription.mediaKey,
                )),
                releases: first,
                compact: true,
              ),
            ],
          );
        }),
      ],
    );
  }
}
