import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:get/get.dart';
import 'package:moviepilot_mobile/modules/subscribe/controllers/subscribe_calendar_controller.dart';
import 'package:moviepilot_mobile/modules/subscribe/models/subscribe_calendar_models.dart';
import 'package:moviepilot_mobile/modules/subscribe/widgets/release_calendar_card.dart';

enum _CalendarView {
  list('列表', CupertinoIcons.list_bullet),
  grid('网格', CupertinoIcons.square_grid_2x2),
  two('网格 x2', CupertinoIcons.square_grid_2x2),
  three('网格 x3', CupertinoIcons.square_grid_3x2),
  five('网格 x5', CupertinoIcons.square_grid_4x3_fill);

  const _CalendarView(this.label, this.icon);
  final String label;
  final IconData icon;
}

class SubscribeCalendarPage extends StatefulWidget {
  const SubscribeCalendarPage({super.key})
    : isTab = false,
      calendarController = null,
      scrollController = null,
      subscriptionActions = null,
      onRefresh = null,
      bottomInset = 24;

  const SubscribeCalendarPage.tab({
    super.key,
    this.calendarController,
    this.scrollController,
    this.subscriptionActions,
    this.onRefresh,
    this.bottomInset = 100,
  }) : isTab = true;

  final bool isTab;
  final SubscribeCalendarController? calendarController;
  final ScrollController? scrollController;
  final Widget? subscriptionActions;
  final Future<void> Function()? onRefresh;
  final double bottomInset;

  static void returnToToday(ScrollController scrollController) {
    if (scrollController.positions.length != 1) return;
    final state = scrollController.position.context.storageContext
        .findAncestorStateOfType<_SubscribeCalendarPageState>();
    if (state != null && state.widget.isTab) state._scrollToToday();
  }

  @override
  State<SubscribeCalendarPage> createState() => _SubscribeCalendarPageState();
}

class _SubscribeCalendarPageState extends State<SubscribeCalendarPage> {
  SubscribeCalendarController get controller =>
      widget.calendarController ?? Get.find<SubscribeCalendarController>();
  ScrollController? _localScroll;
  ScrollController get _scroll =>
      widget.scrollController ?? (_localScroll ??= ScrollController());
  final _target = GlobalKey();
  _CalendarView? _selectedView;
  _CalendarView get _view =>
      _selectedView ??
      (widget.isTab
          ? (MediaQuery.sizeOf(context).shortestSide >= 600
                ? _CalendarView.five
                : _CalendarView.three)
          : _CalendarView.list);
  CalendarMediaKind? _kind;
  int? _days = 30;
  bool _needsInitialJump = true;

  @override
  void initState() {
    super.initState();
    if (widget.isTab) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      controller.notifyWidgetOpened();
      unawaited(controller.load(force: false));
    });
  }

  @override
  void dispose() {
    _localScroll?.dispose();
    super.dispose();
  }

  void _reposition(VoidCallback update) {
    setState(update);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToToday());
  }

  void _scrollToToday({bool refine = true}) {
    if (!mounted || !_scroll.hasClients) return;
    final target = _target.currentContext?.findRenderObject();
    final offset = target is RenderSliver
        ? target.constraints.precedingScrollExtent
        : 0.0;
    final next = offset.clamp(0.0, _scroll.position.maxScrollExtent);
    if ((_scroll.offset - next).abs() < .5) return;
    _scroll.jumpTo(next);
    // 大日程表首轮使用懒布局估算的高度，滚动目标实际布局后一帧再对齐。
    if (refine) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToToday(refine: false),
      );
    }
  }

  PopupMenuEntry<VoidCallback> _choice(
    String text,
    bool selected,
    VoidCallback update,
  ) => PopupMenuItem<VoidCallback>(
    value: () => _reposition(update),
    height: 44,
    child: Semantics(
      selected: selected,
      child: Row(
        children: [
          SizedBox(
            width: 24,
            child: selected
                ? const Icon(CupertinoIcons.check_mark, size: 17)
                : null,
          ),
          Flexible(child: Text(text)),
        ],
      ),
    ),
  );

  PopupMenuEntry<VoidCallback> _section(String title) =>
      PopupMenuItem<VoidCallback>(
        enabled: false,
        height: 28,
        child: Text(
          title,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );

  Widget _displayMenu() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(30),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: dark
                ? [const Color(0xFF2B3A46), const Color(0xFF202C37)]
                : [Colors.white, const Color(0xFFEBF3F9)],
          ),
          border: Border.all(
            color: dark ? Colors.white24 : const Color(0xFFBBC6CF),
            width: .6,
          ),
        ),
        child: PopupMenuButton<VoidCallback>(
          tooltip: '显示选项',
          icon: Icon(_view.icon, size: 22),
          position: PopupMenuPosition.under,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          onSelected: (select) => select(),
          itemBuilder: (_) => [
            _section('内容'),
            for (final (kind, label) in const [
              (null, '全部'),
              (CalendarMediaKind.series, '剧集'),
              (CalendarMediaKind.movie, '电影'),
            ])
              _choice(label, _kind == kind, () => _kind = kind),
            const PopupMenuDivider(),
            _section('日期范围'),
            for (final days in const [30, 90, null])
              _choice(
                days == null ? '全部' : '$days天',
                _days == days,
                () => _days = days,
              ),
            const PopupMenuDivider(),
            _section('显示方式'),
            for (final view in _CalendarView.values)
              _choice(view.label, _view == view, () => _selectedView = view),
            if (!widget.isTab) ...[
              const PopupMenuDivider(),
              PopupMenuItem<VoidCallback>(
                value: _scrollToToday,
                child: const Text('回到今天'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final background = calendarBackground(context);
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        title: const Text(
          '日历',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        centerTitle: false,
        automaticallyImplyLeading: !widget.isTab,
        titleSpacing: !widget.isTab && Navigator.of(context).canPop() ? 0 : 14,
        toolbarHeight: kMinInteractiveDimension,
        backgroundColor: background,
        actionsIconTheme: IconThemeData(
          color: Theme.of(context).brightness == Brightness.dark
              ? Colors.white
              : Colors.black,
        ),
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        actions: [
          _displayMenu(),
          if (widget.subscriptionActions != null) ...[
            const SizedBox(width: 2),
            // 将数字限在右半栏，给大字号的标题和显示按钮保留位置。
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width / 2),
              child: widget.subscriptionActions,
            ),
          ],
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Obx(() {
          final today = controller.today;
          final span = _days;
          final groups = groupCalendarReleases(
            controller.allItems,
            kind: _kind,
            from: span == null
                ? null
                : DateTime(today.year, today.month, today.day - span),
            until: span == null
                ? null
                : DateTime(today.year, today.month, today.day + span),
          );
          final loading = controller.isLoading.value;
          final error = controller.errorText.value;
          final waitingForSubscriptions =
              widget.isTab && !controller.hasLoaded.value && error == null;
          final refresh = widget.onRefresh ?? controller.load;
          return LayoutBuilder(
            builder: (context, constraints) {
              final width = math.min(940.0, constraints.maxWidth);
              final columns = switch (_view) {
                _CalendarView.list => 1,
                _CalendarView.grid => math.max(2, (width / 135).round()),
                _CalendarView.two => 2,
                _CalendarView.three => 3,
                _CalendarView.five => 5,
              };
              final targetDay =
                  groups.firstWhereOrNull(
                    (day) => day.date != null && !day.date!.isBefore(today),
                  ) ??
                  groups.where((day) => day.date != null).lastOrNull;
              if (_needsInitialJump && !loading && targetDay != null) {
                _needsInitialJump = false;
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => _scrollToToday(),
                );
              }
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 940),
                  child: Column(
                    children: [
                      if (loading && groups.isNotEmpty)
                        const LinearProgressIndicator(minHeight: 2),
                      if (error != null)
                        TextButton.icon(
                          onPressed: refresh,
                          icon: const Icon(CupertinoIcons.refresh, size: 16),
                          label: Text(error),
                        ),
                      Expanded(
                        child: RefreshIndicator(
                          onRefresh: refresh,
                          child: CustomScrollView(
                            controller: _scroll,
                            physics: const AlwaysScrollableScrollPhysics(),
                            slivers: [
                              for (final day in groups)
                                SliverMainAxisGroup(
                                  key: day == targetDay
                                      ? _target
                                      : ValueKey(day.date),
                                  slivers: [
                                    PinnedHeaderSliver(
                                      child: ColoredBox(
                                        color: background,
                                        child: Padding(
                                          padding: const EdgeInsets.fromLTRB(
                                            14,
                                            8,
                                            14,
                                            4,
                                          ),
                                          child: CalendarDayHeading(
                                            day: day.date,
                                          ),
                                        ),
                                      ),
                                    ),
                                    SliverLayoutBuilder(
                                      builder: (context, sliver) =>
                                          SliverList.builder(
                                            itemCount:
                                                (day.shows.length / columns)
                                                    .ceil(),
                                            itemBuilder: (_, index) {
                                              final start = index * columns;
                                              final end = math.min(
                                                start + columns,
                                                day.shows.length,
                                              );
                                              return Padding(
                                                padding:
                                                    const EdgeInsets.fromLTRB(
                                                      14,
                                                      0,
                                                      14,
                                                      4,
                                                    ),
                                                child: _row(
                                                  day.date,
                                                  day.shows.sublist(start, end),
                                                  columns,
                                                  sliver.remainingPaintExtent >
                                                      0,
                                                ),
                                              );
                                            },
                                          ),
                                    ),
                                  ],
                                ),
                              if (groups.isEmpty)
                                SliverFillRemaining(
                                  hasScrollBody: false,
                                  child: Center(
                                    child: loading || waitingForSubscriptions
                                        ? const CupertinoActivityIndicator()
                                        : error == null
                                        ? const Text('当前范围内没有上映安排')
                                        : null,
                                  ),
                                ),
                              SliverToBoxAdapter(
                                child: SizedBox(height: widget.bottomInset),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        }),
      ),
    );
  }

  Widget _row(
    DateTime? day,
    List<List<CalendarRelease>> cards,
    int columns,
    bool loadMetadata,
  ) {
    if (_view == _CalendarView.list) {
      final releases = cards.single;
      return ReleaseCalendarCard(
        key: ValueKey((day, releases.first.subscription.mediaKey)),
        releases: releases,
        loadMetadata: loadMetadata,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (int index = 0; index < columns; index++) ...[
            if (index > 0) const SizedBox(width: 6),
            Expanded(
              child: index < cards.length
                  ? ReleaseCalendarCard(
                      key: ValueKey((
                        day,
                        cards[index].first.subscription.mediaKey,
                      )),
                      releases: cards[index],
                      grid: true,
                      loadMetadata: loadMetadata,
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ],
      ),
    );
  }
}
