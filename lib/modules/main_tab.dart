import 'package:flutter/material.dart';

enum MainTab {
  discover(
    2,
    '探索',
    Icons.explore_outlined,
    Icons.explore_rounded,
    'safari.fill',
  ),
  calendar(
    3,
    '日历',
    Icons.calendar_today_outlined,
    Icons.calendar_today_rounded,
    'calendar',
  ),
  dashboard(0, '仪表盘', Icons.home_outlined, Icons.home_rounded, 'house.fill'),
  recommend(1, '推荐', Icons.movie_outlined, Icons.movie_rounded, 'film.fill'),
  search(
    4,
    '搜索',
    Icons.search_rounded,
    Icons.search_rounded,
    'magnifyingglass',
  );

  const MainTab(
    this.preferenceId,
    this.label,
    this.icon,
    this.selectedIcon,
    this.symbol,
  );

  // 沿用已发布版本的存储编号，标签换位不会改变用户上次打开的页面。
  final int preferenceId;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final String symbol;

  static MainTab? fromPreference(int? id) => id == null
      ? null
      : values.firstWhere(
          (tab) => tab.preferenceId == id.clamp(0, values.length - 1),
        );

  // 老路由的 initialIndex 对应上一版的显示顺序，和持久编号是两个不同的接口。
  static MainTab fromLegacyIndex(int index) {
    const previousOrder = [dashboard, discover, recommend, calendar, search];
    return previousOrder[index.clamp(0, previousOrder.length - 1)];
  }
}
