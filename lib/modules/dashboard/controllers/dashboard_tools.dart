import 'package:altman_downloader_control/controller/downloader_config.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/applog/app_log.dart';
import 'package:moviepilot_mobile/modules/multifunction/models/multifunction_config.dart';
import 'package:moviepilot_mobile/modules/multifunction/models/multifunction_models.dart';
import 'package:moviepilot_mobile/services/api_client.dart';
import 'package:moviepilot_mobile/services/app_service.dart';
import 'package:moviepilot_mobile/utils/toast_util.dart';

enum DashboardTool {
  downloader('下载器', 'downloadClients'),
  plugins('插件中心', 'pluginCenter'),
  utilities('实用工具', 'utilities');

  const DashboardTool(this.label, this.id);
  final String label;
  final String id;
}

class DownloaderClientInfo {
  const DownloaderClientInfo({
    required this.name,
    this.type = '',
    this.host = '',
    this.username = '',
    this.password = '',
    this.downloadSpeed = 0,
    this.uploadSpeed = 0,
  });

  final String name;
  final String type;
  final String host;
  final String username;
  final String password;
  final double downloadSpeed;
  final double uploadSpeed;
}

class DownloaderDashboardInfo {
  const DownloaderDashboardInfo({
    this.totalDownloadSpeed = 0,
    this.totalUploadSpeed = 0,
    this.clients = const [],
  });

  final double totalDownloadSpeed;
  final double totalUploadSpeed;
  final List<DownloaderClientInfo> clients;
}

class DashboardTools {
  DashboardTools(this._appService, this._apiClient, this._log, this._isShown);
  final AppService _appService;
  final ApiClient _apiClient;
  final AppLog _log;
  final bool Function(DashboardTool) _isShown;
  final downloaderInfo = const DownloaderDashboardInfo().obs;
  final downloaderDataReady = false.obs;
  final downloaderLoadFailed = false.obs;
  final sidebarNavItems = <PluginSidebarNavItem>[].obs;
  final userCount = RxnInt();
  final _pending = <DashboardTool, Future<void>>{};
  final _lastRefresh = <DashboardTool, DateTime>{};

  List<MultifunctionItem> get utilities => utilityItems
      .where((item) => _appService.canAccessRoute(item.route))
      .toList();

  bool canDisplay(DashboardTool tool) => switch (tool) {
    DashboardTool.downloader => _appService.canAccessRoute('/downloader'),
    DashboardTool.plugins => _appService.canAccessRoute('/plugin'),
    DashboardTool.utilities => utilities.isNotEmpty,
  };

  Future<void> refresh(DashboardTool tool, {bool force = false}) {
    if (!_isShown(tool) || !canDisplay(tool)) return Future.value();
    final pending = _pending[tool];
    if (pending != null) return pending;
    final last = _lastRefresh[tool];
    if (tool != DashboardTool.downloader &&
        !force &&
        last != null &&
        DateTime.now().difference(last) < const Duration(minutes: 5)) {
      return Future.value();
    }
    return _pending[tool] = _refresh(tool).whenComplete(() {
      _pending.remove(tool);
    });
  }

  Future<void> _refresh(DashboardTool tool) async {
    try {
      switch (tool) {
        case DashboardTool.downloader:
          final ok = await _loadDownloaderInfo();
          downloaderLoadFailed.value = !ok;
          if (!ok) return;
          downloaderDataReady.value = true;
        case DashboardTool.plugins:
          if (!await _loadSidebarNav()) return;
        case DashboardTool.utilities:
          if (_appService.canAccessRoute('/user-management')) {
            if (!await _loadUserCount()) return;
          } else {
            userCount.value = null;
          }
      }
      _lastRefresh[tool] = DateTime.now();
    } catch (error, stack) {
      if (tool == DashboardTool.downloader) downloaderLoadFailed.value = true;
      _log.handle(error, stackTrace: stack, message: '加载仪表盘${tool.label}失败');
    }
  }

  Future<void> openRoute(
    String route,
    DashboardTool tool, {
    Object? arguments,
  }) async {
    if (!_appService.canAccessRoute(route)) {
      ToastUtil.info(_appService.accessDeniedMessage(route));
      return;
    }
    await Get.toNamed(route, arguments: arguments);
    await refresh(tool, force: true);
  }

  Future<void> handleSidebarNavTap(PluginSidebarNavItem item) async {
    if (item.pluginId.isEmpty) return;
    final route = item.navKey == 'form'
        ? '/plugin/dynamic-form/form'
        : '/plugin/dynamic-form/page';
    await openRoute(
      route,
      DashboardTool.plugins,
      arguments: {'id': item.pluginId, 'title': item.title},
    );
  }

  bool get _useDownloaderManager =>
      _appService.enableDownloaderManager.value &&
      _appService.canAccessRoute('/downloader-config');

  Future<void> openDownloaderList() => openRoute(
    _useDownloaderManager ? '/downloader-config' : '/downloader',
    DashboardTool.downloader,
  );
  Future<void> openDownloaderClient(DownloaderClientInfo client) async {
    if (!_appService.canAccessRoute('/downloader') &&
        !_appService.canAccessRoute('/downloader-config')) {
      ToastUtil.info(_appService.accessDeniedMessage('/downloader'));
      return;
    }
    if (_useDownloaderManager) {
      var type = _downloaderDetailType(client.type);
      var host = client.host.trim();
      var username = client.username;
      var password = client.password;
      if (host.isEmpty ||
          username.isEmpty ||
          password.isEmpty ||
          type == null) {
        final settings = await _loadDownloaderSettingsByName();
        final setting = settings[client.name];
        type ??= _downloaderDetailType(setting?['type']?.toString() ?? '');
        final settingConfig = setting?['config'] is Map
            ? Map<String, dynamic>.from(setting!['config'] as Map)
            : const <String, dynamic>{};
        host = _firstNonEmpty([host, settingConfig['host'], setting?['host']]);
        username = _firstNonEmpty([
          username,
          settingConfig['username'],
          setting?['username'],
        ]);
        password = _firstNonEmpty([
          password,
          settingConfig['password'],
          setting?['password'],
        ]);
      }
      if (type == null) {
        ToastUtil.warning('下载器类型不支持');
        return;
      }
      if (host.isEmpty) {
        ToastUtil.warning('下载器地址为空，请先在下载器配置中完善连接信息');
        return;
      }
      await Get.toNamed(
        '/downloader-detail',
        arguments: {
          'config': {
            'id': client.name,
            'url': host,
            'username': username,
            'password': password,
            'type': type,
            'name': client.name,
          },
        },
      );
    } else {
      await Get.toNamed('/downloader', parameters: {'name': client.name});
    }
    await refresh(DashboardTool.downloader, force: true);
  }

  DownloaderType? _downloaderDetailType(String type) {
    switch (type.toLowerCase()) {
      case 'qbittorrent':
        return DownloaderType.qbittorrent;
      case 'transmission':
        return DownloaderType.transmission;
      default:
        return null;
    }
  }

  Future<bool> _loadDownloaderInfo() async {
    final clientsResp = await _apiClient.get<List<dynamic>>(
      '/api/v1/download/clients',
    );
    if ((clientsResp.statusCode ?? 0) >= 400 || clientsResp.data == null) {
      if (!downloaderDataReady.value) {
        downloaderInfo.value = const DownloaderDashboardInfo();
      }
      return false;
    }
    final clients = clientsResp.data!
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .where((e) => (e['name']?.toString() ?? '').trim().isNotEmpty)
        .toList();
    final info = <DownloaderClientInfo>[];
    var totalDownSpeed = 0.0;
    var totalUpSpeed = 0.0;
    for (final client in clients) {
      final name = (client['name']?.toString() ?? '').trim();
      final clientConfig = client['config'] is Map
          ? Map<String, dynamic>.from(client['config'] as Map)
          : const <String, dynamic>{};
      final type = client['type']?.toString() ?? '';
      final host = _firstNonEmpty([clientConfig['host'], client['host']]);
      final username = _firstNonEmpty([
        clientConfig['username'],
        client['username'],
      ]);
      final password = _firstNonEmpty([
        clientConfig['password'],
        client['password'],
      ]);
      final resp = await _apiClient.get<Map<String, dynamic>>(
        '/api/v1/dashboard/downloader',
        queryParameters: {'name': name},
      );
      var downSpeed = 0.0;
      var upSpeed = 0.0;
      if ((resp.statusCode ?? 0) < 400 && resp.data != null) {
        final data = resp.data!;
        downSpeed = _asDouble(data['download_speed']);
        upSpeed = _asDouble(data['upload_speed']);
        totalDownSpeed += downSpeed;
        totalUpSpeed += upSpeed;
      }
      info.add(
        DownloaderClientInfo(
          name: name,
          type: type,
          host: host,
          username: username,
          password: password,
          downloadSpeed: downSpeed,
          uploadSpeed: upSpeed,
        ),
      );
    }
    downloaderInfo.value = DownloaderDashboardInfo(
      totalDownloadSpeed: totalDownSpeed,
      totalUploadSpeed: totalUpSpeed,
      clients: info,
    );
    return true;
  }

  Future<Map<String, Map<String, dynamic>>>
  _loadDownloaderSettingsByName() async {
    try {
      final response = await _apiClient.get<dynamic>(
        '/api/v1/system/setting/Downloaders',
      );
      if ((response.statusCode ?? 0) >= 400 || response.data is! Map) {
        return const {};
      }
      final root = Map<String, dynamic>.from(response.data as Map);
      final data = root['data'];
      final value = data is Map ? data['value'] : null;
      if (value is! List) return const {};
      final result = <String, Map<String, dynamic>>{};
      for (final item in value) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final name = (map['name']?.toString() ?? '').trim();
        if (name.isEmpty) continue;
        result[name] = map;
      }
      return result;
    } catch (_) {
      return const {};
    }
  }

  String _firstNonEmpty(List<dynamic> values) {
    for (final value in values) {
      final text = value?.toString().trim() ?? '';
      if (text.isNotEmpty) return text;
    }
    return '';
  }

  Future<bool> _loadUserCount() async {
    if (!_appService.canAccessRoute('/user-management')) {
      userCount.value = null;
      return false;
    }
    final response = await _apiClient.get<dynamic>('/api/v1/user/');
    if ((response.statusCode ?? 0) >= 400) {
      userCount.value = null;
      return false;
    }
    final raw = response.data;
    if (raw is List) {
      userCount.value = raw.length;
      return true;
    }
    userCount.value = null;
    return false;
  }

  Future<bool> _loadSidebarNav() async {
    if (!_appService.canManage) {
      sidebarNavItems.clear();
      return false;
    }
    final response = await _apiClient.get<dynamic>(
      '/api/v1/plugin/sidebar_nav',
    );
    if ((response.statusCode ?? 0) >= 400) {
      sidebarNavItems.clear();
      return false;
    }
    final raw = response.data;
    if (raw is! List) {
      sidebarNavItems.clear();
      return false;
    }
    final items =
        raw
            .whereType<Map<String, dynamic>>()
            .map(PluginSidebarNavItem.fromJson)
            .where((item) {
              if (item.pluginId.isEmpty || item.title.isEmpty) return false;
              if (item.permission == 'manage') return _appService.canManage;
              return true;
            })
            .toList()
          ..sort((a, b) => a.order.compareTo(b.order));
    sidebarNavItems.assignAll(items);
    return true;
  }

  double _asDouble(dynamic value) {
    if (value is double) return value;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value) ?? 0;
    return 0;
  }
}
