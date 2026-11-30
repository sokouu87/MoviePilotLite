import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/widgets/bottom_sheet.dart';

import '../controllers/dashboard_controller.dart';

class EditDashboardPage extends StatefulWidget {
  const EditDashboardPage({super.key});

  @override
  State<EditDashboardPage> createState() => _EditDashboardPageState();
}

class _EditDashboardPageState extends State<EditDashboardPage> {
  final List<String> _allWidgets = [];
  Worker? _waitingForLayout;
  final DashboardController controller = Get.find<DashboardController>();
  final _isLoading = false.obs;
  final Set<String> _selectedWidgets = <String>{};

  static const Map<String, IconData> _widgetIcons = {
    DashboardController.hyruleWidgetName: CupertinoIcons.captions_bubble,
    '下载器': CupertinoIcons.arrow_down_circle_fill,
    '插件中心': CupertinoIcons.square_grid_2x2,
    '实用工具': CupertinoIcons.wrench_fill,
    '站点管理': CupertinoIcons.globe,
    '存储空间': CupertinoIcons.folder_fill,
    '媒体统计': CupertinoIcons.chart_pie_fill,
    '推荐媒体': CupertinoIcons.sparkles,
    '最近入库': CupertinoIcons.chart_bar_alt_fill,
    '实时速率': CupertinoIcons.speedometer,
    '后台任务': CupertinoIcons.list_bullet_below_rectangle,
    'CPU': CupertinoIcons.gauge,
    '内存': CupertinoIcons.memories,
    '网络流量': CupertinoIcons.arrow_up_arrow_down,
    '我的媒体库': CupertinoIcons.rectangle_stack_fill,
    '继续观看': CupertinoIcons.play_circle_fill,
    '最近添加': CupertinoIcons.film_fill,
    '近期整理': CupertinoIcons.checkmark_seal_fill,
    '快捷操作': CupertinoIcons.square_grid_2x2_fill,
    '系统信息': CupertinoIcons.info_circle_fill,
  };

  static const Map<String, String> _widgetDescriptions = {
    DashboardController.hyruleWidgetName: '最近 3 部电影与字幕操作',
    '下载器': '下载客户端与实时速度',
    '插件中心': '已启用的插件入口',
    '实用工具': '整理、文件与工作流',
    '站点管理': '站点数量、分享率与上传下载量',
    '存储空间': '总容量与使用率',
    '媒体统计': '电影、剧集与本月新增',
    '推荐媒体': '热门榜单横幅轮播',
    '最近入库': '近 7 天入库趋势',
    '实时速率': '下载器上传下载速率',
    '后台任务': '定时服务与整理队列',
    'CPU': '处理器负载曲线',
    '内存': '内存占用曲线',
    '网络流量': '上下行流量',
    '我的媒体库': '媒体服务器媒体库',
    '继续观看': '从上次进度继续',
    '最近添加': '媒体服务器最新入库',
    '近期整理': '最近整理成功记录',
    '快捷操作': '常用工具入口',
    '系统信息': '主机、系统与版本',
  };

  @override
  void initState() {
    super.initState();
    if (controller.layoutReady.value) {
      _readLayout();
    } else {
      _waitingForLayout = once(controller.layoutReady, (_) {
        if (mounted) setState(_readLayout);
      });
    }
  }

  void _readLayout() {
    _allWidgets.addAll(controller.orderedWidgetNames);
    _selectedWidgets.addAll(controller.displayedWidgets);
  }

  @override
  void dispose() {
    _waitingForLayout?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return BottomSheetWidget(
      header: AppBar(
        backgroundColor: theme.scaffoldBackgroundColor,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded),
          onPressed: () => Get.back(),
        ),
        title: const Text('编辑仪表盘'),
        centerTitle: false,
        actions: [
          TextButton(
            onPressed: _allWidgets.isEmpty ? null : _toggleAll,
            child: Text(
              _selectedWidgets.length == _allWidgets.length ? '全不选' : '全选',
            ),
          ),
          Obx(
            () => _isLoading.value
                ? const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: CupertinoActivityIndicator(),
                  )
                : IconButton(
                    icon: const Icon(Icons.done_rounded),
                    tooltip: '保存仪表盘',
                    onPressed: _allWidgets.isEmpty ? null : _saveChanges,
                  ),
          ),
        ],
      ),
      builder: (context, scrollController) => _allWidgets.isEmpty
          ? const Center(child: CupertinoActivityIndicator())
          : ReorderableListView.builder(
              scrollController: scrollController,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              buildDefaultDragHandles: false,
              itemCount: _allWidgets.length,
              onReorder: (oldIndex, newIndex) {
                if (newIndex > oldIndex) newIndex--;
                setState(() {
                  final name = _allWidgets.removeAt(oldIndex);
                  _allWidgets.insert(newIndex, name);
                });
              },
              itemBuilder: (context, index) {
                final name = _allWidgets[index];
                final selected = _selectedWidgets.contains(name);
                return ListTile(
                  key: ValueKey(name),
                  leading: Icon(
                    _widgetIcons[name],
                    color: selected ? theme.colorScheme.primary : null,
                  ),
                  title: Text(DashboardController.displayNameOf(name)),
                  subtitle: Text(_widgetDescriptions[name] ?? ''),
                  onTap: () => _setSelected(name, !selected),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Switch.adaptive(
                        value: selected,
                        onChanged: (enabled) => _setSelected(name, enabled),
                      ),
                      ReorderableDragStartListener(
                        index: index,
                        child: Semantics(
                          label: '拖动排序',
                          child: SizedBox(
                            width: 44,
                            height: 48,
                            child: Icon(
                              Icons.drag_handle,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }

  void _setSelected(String name, bool enabled) {
    setState(() {
      if (enabled) {
        _selectedWidgets.add(name);
      } else {
        _selectedWidgets.remove(name);
      }
    });
  }

  void _toggleAll() {
    setState(() {
      if (_selectedWidgets.length == _allWidgets.length) {
        _selectedWidgets.clear();
      } else {
        _selectedWidgets.addAll(_allWidgets);
      }
    });
  }

  Future<void> _saveChanges() async {
    if (_isLoading.value) return;
    _isLoading.value = true;
    try {
      final visible = _allWidgets
          .where((name) => _selectedWidgets.contains(name))
          .toList();

      await controller.applyLocalDashboardLayout(
        visible,
        allInOrder: _allWidgets,
      );
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      Get.snackbar('保存失败', '更新 Dashboard 配置失败，请重试');
    } finally {
      _isLoading.value = false;
    }
  }
}
