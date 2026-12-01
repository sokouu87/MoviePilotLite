import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_floating_bottom_bar/flutter_floating_bottom_bar.dart';
import 'package:get/get.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart';
import 'package:moviepilot_mobile/modules/agent/pages/agent_chat_page.dart';
import 'package:moviepilot_mobile/modules/dashboard/controllers/dashboard_controller.dart';
import 'package:moviepilot_mobile/modules/dashboard/pages/dashboard_page.dart';
import 'package:moviepilot_mobile/modules/discover/controllers/discover_controller.dart';
import 'package:moviepilot_mobile/modules/main_tab.dart';
import 'package:moviepilot_mobile/modules/multifunction/controllers/multifunction_controller.dart';
import 'package:moviepilot_mobile/modules/multifunction/pages/multifunction_page.dart';
import 'package:moviepilot_mobile/modules/plugin/controllers/plugin_controller.dart';
import 'package:moviepilot_mobile/modules/recommend/controllers/recommend_controller.dart';
import 'package:moviepilot_mobile/modules/recommend/pages/recommend_page.dart';
import 'package:moviepilot_mobile/modules/search/controllers/search_index_controller.dart';
import 'package:moviepilot_mobile/modules/search/pages/search_index_page.dart';
import 'package:moviepilot_mobile/modules/subscribe/pages/subscribe_calendar_page.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/services/ios_widget_navigation_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:moviepilot_mobile/utils/prefs_keys.dart';
import 'package:moviepilot_mobile/utils/toast_util.dart';
import 'package:moviepilot_mobile/widgets/floating_glass_surface.dart';

class Index extends StatefulWidget {
  const Index({
    super.key,
    this.initialTab,
    this.initialIndex,
    this.now = DateTime.now,
  });

  final MainTab? initialTab;
  final int? initialIndex;
  final DateTime Function() now;

  @override
  State<Index> createState() => _IndexState();
}

class _IndexState extends State<Index> with WidgetsBindingObserver {
  static const _floatingBarHeight = 58.0;
  static const _floatingBarOffset = 16.0;
  static const _nativeGlassBarSideMargin = 20.0;
  final _appService = Get.find<AppService>();
  final _widgetNavigationService = Get.find<IosWidgetNavigationService>();
  // Stable key so the tab body's element (and its page states/contexts) is
  // reparented rather than torn down when the Scaffold body swaps between the
  // floating bottom bar and the bare stack (e.g. when hiding the nav bar).
  final _tabBodyKey = GlobalKey();
  late int _calendarDay;
  Timer? _midnight;
  late final List<ScrollController> _tabScrollControllers;
  MainTab _selectedTab = MainTab.dashboard;
  int _agentFocusRequest = 0;
  bool _initialIndexApplied = false;
  bool _openExploreInitially = false;
  bool _restoreSuppressed = false;
  ScrollController? _activeScrollController;
  late final Future<bool> _supportsNativeGlassNavBar;

  /// 已经构建过的 Tab 下标：IndexedStack 会同时 build 与 layout 所有子页，
  /// 只把访问过的 Tab 真正放进去，其余用占位，避免启动时五个页面一起拉数据。
  final Set<MainTab> _builtTabs = {};

  List<NativeGlassNavBarItem> get _nativeTabs => [
    for (final tab in MainTab.navigationTabs)
      NativeGlassNavBarItem(
        label: tab.label,
        symbol: tab.symbol,
        calendarDay: tab == MainTab.calendar ? _calendarDay : null,
      ),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _calendarDay = _scheduleNextMidnight();
    _supportsNativeGlassNavBar = LiquidGlassHelper.isLiquidGlassSupported();
    _tabScrollControllers = List.generate(
      MainTab.navigationTabs.length,
      (_) => ScrollController(),
    );
    _applyInitialIndex();
    if (!_initialIndexApplied) {
      _restoreSelectedIndex();
    }
    // 控制器按需创建：首次构建对应 Tab 页（或别处首次 find）时才初始化，
    // 它们的 onInit/onReady 都会立刻发请求，不能在启动时一起跑。
    Get.lazyPut(() => DashboardController(), fenix: true);
    Get.lazyPut(() => RecommendController(), fenix: true);
    Get.lazyPut(() => DiscoverController(), fenix: true);
    Get.lazyPut(() => MultifunctionController(), fenix: true);
    Get.lazyPut(() => SearchIndexController(), fenix: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _widgetNavigationService.navigateToPendingRoute();
      _runPluginAutoBackupOnLaunch();
    });
  }

  int _scheduleNextMidnight() {
    final now = widget.now().toLocal();
    final nextMidnight = DateTime(now.year, now.month, now.day + 1);
    _midnight?.cancel();
    _midnight = Timer(nextMidnight.difference(now), _refreshCalendarDay);
    return now.day;
  }

  void _refreshCalendarDay() {
    final day = _scheduleNextMidnight();
    if (day != _calendarDay) setState(() => _calendarDay = day);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshCalendarDay();
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _midnight?.cancel();
    }
  }

  Future<void> _runPluginAutoBackupOnLaunch() async {
    if (!_appService.hasLoggedInSession) return;
    if (!_appService.canManage) return;
    if (!Get.isRegistered<PluginController>()) {
      Get.put(PluginController(), permanent: true);
    }
    // 稍延后，等 session/scope 与网络就绪
    await Future<void>.delayed(const Duration(milliseconds: 800));
    if (!mounted) return;
    await Get.find<PluginController>().runDailyAutoBackupIfNeeded();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _midnight?.cancel();
    for (final controller in _tabScrollControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _applyInitialIndex() {
    final args = Get.arguments;
    final entry =
        widget.initialTab ??
        widget.initialIndex ??
        (args is Map ? args['initialTab'] ?? args['initialIndex'] : null);
    final tab = switch (entry) {
      MainTab tab => tab,
      int index => MainTab.fromLegacyIndex(index),
      _ => null,
    };
    if (tab != null) {
      _selectedTab = tab == MainTab.discover ? MainTab.recommend : tab;
      _openExploreInitially = tab == MainTab.discover;
      _initialIndexApplied = true;
    }
  }

  Future<void> _restoreSelectedIndex() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = MainTab.fromPreference(prefs.getInt(kIndexLastTabKey));
      if (stored == null) return;
      if (_restoreSuppressed) return;
      final target = stored == MainTab.discover ? MainTab.recommend : stored;
      final allowed = _coerceAllowedTab(target);
      if (allowed == _selectedTab) return;
      if (!mounted) return;
      setState(() {
        _selectedTab = allowed;
        _openExploreInitially =
            stored == MainTab.discover && allowed == MainTab.recommend;
      });
    } catch (_) {
      // ignore restore failures
    }
  }

  Future<void> _persistSelectedTab(MainTab tab) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(kIndexLastTabKey, tab.preferenceId);
    } catch (_) {
      // ignore persist failures
    }
  }

  void _stopCurrentScrollMomentum() {
    final controller = _activeScrollController;
    if (controller != null &&
        controller.hasClients &&
        controller.position.isScrollingNotifier.value) {
      controller.jumpTo(controller.offset);
    }
  }

  bool _canOpenTab(MainTab tab) {
    switch (tab) {
      case MainTab.recommend:
      case MainTab.discover:
        return _appService.canDiscovery;
      case MainTab.search:
        return _appService.canBrowseMediaCatalog;
      default:
        return true;
    }
  }

  MainTab _coerceAllowedTab(MainTab tab) =>
      _canOpenTab(tab) ? tab : MainTab.dashboard;

  void _showTabPermissionDenied(MainTab tab) {
    switch (tab) {
      case MainTab.recommend:
      case MainTab.discover:
        ToastUtil.info('当前帐号无发现内容权限');
        return;
      case MainTab.search:
        ToastUtil.info('请先登录');
        return;
      default:
        return;
    }
  }

  void _handleTabTap(MainTab tab) {
    _restoreSuppressed = true;
    _stopCurrentScrollMomentum();
    if (!_canOpenTab(tab)) {
      _showTabPermissionDenied(tab);
      return;
    }
    if (tab == MainTab.calendar) {
      // 已打开的日历保留在 IndexedStack 中；切回和重按都定位到今天。
      SubscribeCalendarPage.returnToToday(_tabScrollControllers[tab.index]);
      if (tab == _selectedTab) return;
    }
    if (tab != _selectedTab) {
      if (_selectedTab == MainTab.search) {
        Get.find<SearchIndexController>().focusNode.unfocus();
      }
      if (_selectedTab == MainTab.ai) {
        FocusManager.instance.primaryFocus?.unfocus();
      }
      setState(() => _selectedTab = tab);
      _persistSelectedTab(tab);
    }
    if (tab == MainTab.ai) {
      setState(() => _agentFocusRequest++);
    }
    if (tab == MainTab.search) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selectedTab == MainTab.search) {
          Get.find<SearchIndexController>().requestSearchBarFocus();
        }
      });
    }
    if (tab == MainTab.calendar &&
        Get.isRegistered<MultifunctionController>()) {
      Get.find<MultifunctionController>().refreshDashboard();
    }
  }

  void _onTabTap(int index) {
    final before = _selectedTab;
    final target = MainTab.navigationTabs[index];
    _handleTabTap(target);
    if (before == _selectedTab && target != before) {
      setState(() {});
    }
  }

  Widget _buildTabBody(
    MainTab activeTab, {
    bool floatingBar = false,
    bool nativeGlass = false,
    double? bottomBarWidth,
  }) {
    _activeScrollController = _tabScrollControllers[activeTab.index];
    _builtTabs.add(activeTab);
    return IndexedStack(
      key: _tabBodyKey,
      index: activeTab.index,
      children: [
        for (final tab in MainTab.navigationTabs)
          _builtTabs.contains(tab)
              ? _buildTabPage(tab, floatingBar, nativeGlass, bottomBarWidth)
              : const SizedBox.shrink(),
      ],
    );
  }

  Widget _buildTabPage(
    MainTab tab,
    bool floatingBar,
    bool nativeGlass,
    double? bottomBarWidth,
  ) {
    final scrollController = _tabScrollControllers[tab.index];
    final floatingBarInset = floatingBar
        ? _floatingBarHeight + _floatingBarOffset
        : 0.0;
    switch (tab) {
      case MainTab.dashboard:
        return DashboardPage(scrollController: scrollController);
      case MainTab.recommend:
        return RecommendPage(
          scrollController: scrollController,
          floatingBarInset: floatingBarInset,
          categoryBarWidth: bottomBarWidth,
          nativeGlass: nativeGlass,
          initialExplore: _openExploreInitially,
        );
      case MainTab.ai:
        return Obx(() {
          if (!_appService.aiAgentEnabled.value ||
              !_appService.hasLoggedInSession ||
              _appService.agentCacheScopeKey.value.isEmpty) {
            return const Scaffold(
              body: Center(child: Text('当前服务器未启用 AI Agent')),
            );
          }
          return AgentChatPage(
            embedded: true,
            bottomInset: floatingBarInset,
            focusRequest: _agentFocusRequest,
          );
        });
      case MainTab.discover:
        throw StateError('探索在推荐页中打开');
      case MainTab.calendar:
        return MultifunctionPage(
          scrollController: scrollController,
          floatingBarInset: floatingBarInset,
        );
      case MainTab.search:
        return SearchIndexPage(scrollController: scrollController);
    }
  }

  Widget _buildFloatingBottomBar(Widget body, double barWidth) {
    return BottomBar(
      body: body,
      showIcon: false,
      layout: BottomBarLayout(
        width: barWidth,
        offset: _floatingBarOffset,
        borderRadius: BorderRadius.circular(28),
        clip: Clip.none,
        fit: StackFit.expand,
      ),
      scrollBehavior: const BottomBarScrollBehavior(hideOnScroll: false),
      theme: const BottomBarThemeData(
        barDecoration: BoxDecoration(
          borderRadius: BorderRadius.all(Radius.circular(28)),
        ),
      ),
      child: SizedBox(
        height: _floatingBarHeight,
        child: FloatingGlassSurface(
          borderRadius: BorderRadius.circular(28),
          child: Material(
            type: MaterialType.transparency,
            child: Row(
              children: [
                for (final tab in MainTab.navigationTabs)
                  Expanded(
                    child: _FloatingTabItem(
                      label: tab.label,
                      icon: tab.icon,
                      selectedIcon: tab.selectedIcon,
                      calendarDay: tab == MainTab.calendar
                          ? _calendarDay
                          : null,
                      selected: _selectedTab == tab,
                      onTap: () => _onTabTap(tab.index),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final allowedTab = _coerceAllowedTab(_selectedTab);
    if (allowedTab != _selectedTab) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _selectedTab = allowedTab;
        });
        _persistSelectedTab(allowedTab);
      });
    }

    return FutureBuilder<bool>(
      future: _supportsNativeGlassNavBar,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            extendBody: true,
            body: _buildTabBody(allowedTab),
          );
        }

        final useNativeGlass = snapshot.data == true;

        return Obx(() {
          final hideNav = _appService.hideBottomNavBar.value;
          final availableWidth =
              MediaQuery.sizeOf(context).width -
              MediaQuery.paddingOf(context).horizontal;
          final bottomBarWidth = useNativeGlass
              ? (availableWidth - 2 * _nativeGlassBarSideMargin).clamp(
                  0.0,
                  double.infinity,
                )
              : (availableWidth - 2 * _floatingBarOffset).clamp(0.0, 460.0);
          final tabBody = _buildTabBody(
            allowedTab,
            floatingBar: !useNativeGlass && !hideNav,
            nativeGlass: useNativeGlass,
            bottomBarWidth: hideNav ? null : bottomBarWidth,
          );
          return Scaffold(
            backgroundColor: Colors.transparent,
            extendBody: true,
            body: useNativeGlass || hideNav
                ? tabBody
                : _buildFloatingBottomBar(tabBody, bottomBarWidth),
            bottomNavigationBar: useNativeGlass && !hideNav
                ? NativeGlassNavBar(
                    tabs: _nativeTabs,
                    showLabels: false,
                    currentIndex: allowedTab.index,
                    tintColor: Theme.of(context).primaryColor,
                    onTap: _onTabTap,
                  )
                : null,
          );
        });
      },
    );
  }
}

class _FloatingTabItem extends StatelessWidget {
  const _FloatingTabItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.calendarDay,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final int? calendarDay;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = selected
        ? colorScheme.primary
        : colorScheme.onSurfaceVariant.withValues(alpha: 0.72);

    final glyph = Icon(
      selected && calendarDay == null ? selectedIcon : icon,
      color: color,
      size: 24,
    );
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      value: calendarDay == null ? null : '今天$calendarDay日',
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: SizedBox.expand(
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: selected
                      ? colorScheme.primary.withValues(alpha: 0.12)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(22),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: ExcludeSemantics(
                    child: calendarDay == null
                        ? glyph
                        : Stack(
                            children: [
                              glyph,
                              Positioned(
                                top: 12,
                                left: 2,
                                right: 2,
                                child: Text(
                                  '$calendarDay',
                                  textAlign: TextAlign.center,
                                  textScaler: TextScaler.noScaling,
                                  style: TextStyle(
                                    color: color,
                                    fontSize: 10,
                                    height: 1,
                                    fontWeight: FontWeight.w700,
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
        ),
      ),
    );
  }
}
