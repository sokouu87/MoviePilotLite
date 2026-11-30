import 'package:flutter/material.dart';
import 'package:flutter_floating_bottom_bar/flutter_floating_bottom_bar.dart';
import 'package:get/get.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart';
import 'package:moviepilot_mobile/modules/dashboard/controllers/dashboard_controller.dart';
import 'package:moviepilot_mobile/modules/dashboard/pages/dashboard_page.dart';
import 'package:moviepilot_mobile/modules/discover/controllers/discover_controller.dart';
import 'package:moviepilot_mobile/modules/discover/pages/discover_page.dart';
import 'package:moviepilot_mobile/modules/main_tab.dart';
import 'package:moviepilot_mobile/modules/multifunction/controllers/multifunction_controller.dart';
import 'package:moviepilot_mobile/modules/multifunction/pages/multifunction_page.dart';
import 'package:moviepilot_mobile/modules/plugin/controllers/plugin_controller.dart';
import 'package:moviepilot_mobile/modules/recommend/controllers/recommend_controller.dart';
import 'package:moviepilot_mobile/modules/recommend/pages/recommend_page.dart';
import 'package:moviepilot_mobile/modules/search/controllers/search_index_controller.dart';
import 'package:moviepilot_mobile/modules/search/pages/search_index_page.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/services/ios_widget_navigation_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:moviepilot_mobile/utils/prefs_keys.dart';
import 'package:moviepilot_mobile/utils/toast_util.dart';

class Index extends StatefulWidget {
  const Index({super.key, this.initialIndex});

  final int? initialIndex;

  @override
  State<Index> createState() => _IndexState();
}

class _IndexState extends State<Index> {
  static const _floatingBarHeight = 58.0;
  static const _floatingBarOffset = 16.0;
  final _appService = Get.find<AppService>();
  final _widgetNavigationService = Get.find<IosWidgetNavigationService>();
  // Stable key so the tab body's element (and its page states/contexts) is
  // reparented rather than torn down when the Scaffold body swaps between the
  // floating bottom bar and the bare stack (e.g. when hiding the nav bar).
  final _tabBodyKey = GlobalKey();
  late final List<ScrollController> _tabScrollControllers;
  MainTab _selectedTab = MainTab.dashboard;
  bool _initialIndexApplied = false;
  bool _restoreSuppressed = false;
  ScrollController? _activeScrollController;
  late final Future<bool> _supportsNativeGlassNavBar;

  /// 已经构建过的 Tab 下标：IndexedStack 会同时 build 与 layout 所有子页，
  /// 只把访问过的 Tab 真正放进去，其余用占位，避免启动时五个页面一起拉数据。
  final Set<MainTab> _builtTabs = {};

  List<NativeGlassNavBarItem> get _nativeTabs => [
    for (final tab in MainTab.values)
      NativeGlassNavBarItem(label: tab.label, symbol: tab.symbol),
  ];

  @override
  void initState() {
    super.initState();
    _supportsNativeGlassNavBar = LiquidGlassHelper.isLiquidGlassSupported();
    _tabScrollControllers = List.generate(
      MainTab.values.length,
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
    for (final controller in _tabScrollControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  void _applyInitialIndex() {
    final raw = widget.initialIndex;
    if (raw != null) {
      _selectedTab = MainTab.values[raw.clamp(0, MainTab.values.length - 1)];
      _initialIndexApplied = true;
      return;
    }
    final args = Get.arguments;
    if (args is Map && args['initialIndex'] is int) {
      _selectedTab =
          MainTab.values[(args['initialIndex'] as int).clamp(
            0,
            MainTab.values.length - 1,
          )];
      _initialIndexApplied = true;
    }
  }

  Future<void> _restoreSelectedIndex() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = MainTab.fromPreference(prefs.getInt(kIndexLastTabKey));
      if (stored == null) return;
      if (_restoreSuppressed) return;
      final allowed = _coerceAllowedTab(stored);
      if (allowed == _selectedTab) return;
      if (!mounted) return;
      setState(() {
        _selectedTab = allowed;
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
    if (tab != _selectedTab) {
      if (_selectedTab == MainTab.search) {
        Get.find<SearchIndexController>().focusNode.unfocus();
      }
      setState(() => _selectedTab = tab);
      _persistSelectedTab(tab);
    }
    if (tab == MainTab.search) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selectedTab == MainTab.search) {
          Get.find<SearchIndexController>().requestSearchBarFocus();
        }
      });
    }
    if (tab == MainTab.more && Get.isRegistered<MultifunctionController>()) {
      Get.find<MultifunctionController>().refreshDashboard();
    }
  }

  void _onTabTap(int index) {
    final before = _selectedTab;
    _handleTabTap(MainTab.values[index]);
    if (before == _selectedTab) {
      setState(() {});
    }
  }

  Widget _buildTabBody(MainTab activeTab, {bool floatingBar = false}) {
    _activeScrollController = _tabScrollControllers[activeTab.index];
    _builtTabs.add(activeTab);
    return IndexedStack(
      key: _tabBodyKey,
      index: activeTab.index,
      children: [
        for (final tab in MainTab.values)
          _builtTabs.contains(tab)
              ? _buildTabPage(tab, floatingBar)
              : const SizedBox.shrink(),
      ],
    );
  }

  Widget _buildTabPage(MainTab tab, bool floatingBar) {
    final scrollController = _tabScrollControllers[tab.index];
    switch (tab) {
      case MainTab.dashboard:
        return DashboardPage(scrollController: scrollController);
      case MainTab.recommend:
        return RecommendPage(
          scrollController: scrollController,
          floatingBarInset: floatingBar
              ? _floatingBarHeight + _floatingBarOffset
              : 0,
        );
      case MainTab.discover:
        return DiscoverPage(scrollController: scrollController);
      case MainTab.more:
        return MultifunctionPage(scrollController: scrollController);
      case MainTab.search:
        return SearchIndexPage(scrollController: scrollController);
    }
  }

  Widget _buildFloatingBottomBar(Widget body) {
    final colorScheme = Theme.of(context).colorScheme;
    final barWidth = (MediaQuery.sizeOf(context).width - 32).clamp(0.0, 460.0);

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
      theme: BottomBarThemeData(
        barDecoration: BoxDecoration(
          color: colorScheme.surface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: colorScheme.outlineVariant.withValues(alpha: 0.42),
          ),
          boxShadow: [
            BoxShadow(
              color: colorScheme.shadow.withValues(alpha: 0.16),
              blurRadius: 24,
              offset: const Offset(0, 10),
            ),
          ],
        ),
      ),
      child: SizedBox(
        height: _floatingBarHeight,
        child: Row(
          children: [
            for (final tab in MainTab.values)
              Expanded(
                child: _FloatingTabItem(
                  label: tab.label,
                  icon: tab.icon,
                  selectedIcon: tab.selectedIcon,
                  selected: _selectedTab == tab,
                  onTap: () => _onTabTap(tab.index),
                ),
              ),
          ],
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
          final tabBody = _buildTabBody(
            allowedTab,
            floatingBar: !useNativeGlass && !hideNav,
          );
          return Scaffold(
            backgroundColor: Colors.transparent,
            extendBody: true,
            body: useNativeGlass || hideNav
                ? tabBody
                : _buildFloatingBottomBar(tabBody),
            bottomNavigationBar: useNativeGlass && !hideNav
                ? NativeGlassNavBar(
                    tabs: _nativeTabs,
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
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = selected
        ? colorScheme.primary
        : colorScheme.onSurfaceVariant.withValues(alpha: 0.72);

    return Tooltip(
      message: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(selected ? selectedIcon : icon, color: color, size: 22),
              const SizedBox(height: 2),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: color,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
