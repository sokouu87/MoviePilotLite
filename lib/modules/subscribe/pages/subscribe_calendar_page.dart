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

enum _CalendarFilter { all, series, movie, month, quarter, unlimited }

class SubscribeCalendarPage extends StatefulWidget {
  const SubscribeCalendarPage({super.key})
    : isTab = false,
      calendarController = null,
      scrollController = null,
      subscriptionActions = null,
      overflowAction = null,
      onRefresh = null,
      bottomInset = 24;

  const SubscribeCalendarPage.tab({
    super.key,
    this.calendarController,
    this.scrollController,
    this.subscriptionActions,
    this.overflowAction,
    this.onRefresh,
    this.bottomInset = 100,
  }) : isTab = true;

  final bool isTab;
  final SubscribeCalendarController? calendarController;
  final ScrollController? scrollController;
  final Widget? subscriptionActions;
  final Widget? overflowAction;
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
  _CalendarView _view = _CalendarView.list;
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

  void _selectFilter(_CalendarFilter filter) {
    _reposition(() {
      switch (filter) {
        case _CalendarFilter.all:
          _kind = null;
        case _CalendarFilter.series:
          _kind = CalendarMediaKind.series;
        case _CalendarFilter.movie:
          _kind = CalendarMediaKind.movie;
        case _CalendarFilter.month:
          _days = 30;
        case _CalendarFilter.quarter:
          _days = 90;
        case _CalendarFilter.unlimited:
          _days = null;
      }
    });
  }

  PopupMenuEntry<T> _choice<T>(T value, String text, bool selected) =>
      PopupMenuItem<T>(
        value: value,
        height: 42,
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: selected
                  ? const Icon(CupertinoIcons.check_mark, size: 17)
                  : null,
            ),
            Text(text),
          ],
        ),
      );

  PopupMenuEntry<_CalendarFilter> _section(String title) =>
      PopupMenuItem<_CalendarFilter>(
        enabled: false,
        height: 32,
        child: Text(
          title,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      );

  Widget _pill(List<Widget> buttons) {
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
        child: Row(mainAxisSize: MainAxisSize.min, children: buttons),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final background = calendarBackground(context);
    final scaler = MediaQuery.textScalerOf(context);
    final width = MediaQuery.sizeOf(context).width;
    // 给日期、筛选、视图和更多各保留一个标准点按目标，再核算两个订阅计数的空间。
    final controlsWidth =
        20 +
        scaler.scale(18) * 2 +
        10 +
        3 * 48 +
        10 +
        18 +
        (widget.overflowAction == null ? 0 : 48) +
        72 +
        5 * scaler.scale(13);
    final countsBelow =
        widget.subscriptionActions != null && width < controlsWidth;
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
    );
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        title: const Text(
          '日历',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
        ),
        centerTitle: false,
        automaticallyImplyLeading: !widget.isTab,
        titleSpacing: !widget.isTab && Navigator.of(context).canPop() ? 0 : 20,
        toolbarHeight: 56,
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
          _pill([
            IconButton(
              icon: const Icon(CupertinoIcons.calendar, size: 26),
              tooltip: '今天',
              onPressed: _scrollToToday,
            ),
          ]),
          const SizedBox(width: 10),
          _pill([
            PopupMenuButton<_CalendarFilter>(
              tooltip: '筛选',
              position: PopupMenuPosition.under,
              shape: buttonShape,
              icon: const Icon(
                CupertinoIcons.line_horizontal_3_decrease,
                size: 26,
              ),
              onSelected: _selectFilter,
              itemBuilder: (_) => [
                _section('内容'),
                _choice(_CalendarFilter.all, '全部', _kind == null),
                _choice(
                  _CalendarFilter.series,
                  '剧集',
                  _kind == CalendarMediaKind.series,
                ),
                _choice(
                  _CalendarFilter.movie,
                  '电影',
                  _kind == CalendarMediaKind.movie,
                ),
                const PopupMenuDivider(),
                _section('日期范围'),
                _choice(_CalendarFilter.month, '30天', _days == 30),
                _choice(_CalendarFilter.quarter, '90天', _days == 90),
                _choice(_CalendarFilter.unlimited, '全部', _days == null),
              ],
            ),
            PopupMenuButton<_CalendarView>(
              tooltip: '视图模式，${_view.label}',
              position: PopupMenuPosition.under,
              shape: buttonShape,
              icon: Icon(_view.icon, size: 26),
              onSelected: (view) => _reposition(() => _view = view),
              itemBuilder: (_) => [
                for (final view in _CalendarView.values)
                  _choice(view, view.label, _view == view),
              ],
            ),
          ]),
          if (!countsBelow && widget.subscriptionActions != null) ...[
            const SizedBox(width: 6),
            widget.subscriptionActions!,
          ],
          if (widget.overflowAction != null) widget.overflowAction!,
          const SizedBox(width: 18),
        ],
        bottom: countsBelow
            ? PreferredSize(
                preferredSize: const Size.fromHeight(44),
                child: Padding(
                  padding: const EdgeInsetsDirectional.only(end: 18),
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: SizedBox(
                      height: 44,
                      child: widget.subscriptionActions,
                    ),
                  ),
                ),
              )
            : null,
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
                                            20,
                                            16,
                                            20,
                                            16,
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
                                                      20,
                                                      0,
                                                      20,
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
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: ReleaseCalendarCard(
          key: ValueKey((day, releases.first.subscription.mediaKey)),
          releases: releases,
          loadMetadata: loadMetadata,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (int index = 0; index < columns; index++) ...[
            if (index > 0) const SizedBox(width: 8),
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
