import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:moviepilot_mobile/modules/search_result/controllers/search_result_controller.dart';
import 'package:moviepilot_mobile/modules/search_result/widgets/sort_pull_down_widget.dart';

class SearchResultBottomBar extends StatelessWidget {
  const SearchResultBottomBar({
    super.key,
    required this.keyword,
    required this.onKeywordChanged,
    required this.hasFilters,
    required this.onFilter,
    required this.sortKey,
    required this.sortDirection,
    required this.onSortKeyChanged,
    required this.onToggleSortDirection,
    this.progress,
  });

  static const height = 52.0;
  static const _hint = '筛选标题、描述、站点…';

  final String keyword;
  final ValueChanged<String> onKeywordChanged;
  final bool hasFilters;
  final VoidCallback onFilter;
  final SearchResultSortKey sortKey;
  final SortDirection sortDirection;
  final ValueChanged<SearchResultSortKey> onSortKeyChanged;
  final VoidCallback onToggleSortDirection;
  final Widget? progress;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hintColor = Color.lerp(colors.onSurfaceVariant, colors.onSurface, .2);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: colors.surface,
        elevation: 4,
        shadowColor: colors.shadow,
        shape: StadiumBorder(side: BorderSide(color: colors.outlineVariant)),
        child: SizedBox(
          height: height,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: progress == null ? 4 : 16,
            ),
            child:
                progress ??
                Row(
                  children: [
                    SortPullDownWidget<SearchResultSortKey>(
                      iconOnly: true,
                      isAscending: sortDirection == SortDirection.asc,
                      currentValue: sortKey,
                      options: SearchResultSortKey.values,
                      labelBuilder: _sortLabel,
                      onDirectionChanged: (_) => onToggleSortDirection(),
                      onValueChanged: onSortKeyChanged,
                    ),
                    Expanded(
                      child: Material(
                        color: colors.surfaceContainerHigh,
                        shape: const StadiumBorder(),
                        child: InkWell(
                          customBorder: const StadiumBorder(),
                          onTap: () => _openKeywordSheet(context),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            child: SizedBox(
                              height: 40,
                              child: Row(
                                children: [
                                  Icon(
                                    CupertinoIcons.search,
                                    size: 17,
                                  color: hintColor,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      keyword.isEmpty ? _hint : keyword,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 13,
                                      color: keyword.isEmpty
                                          ? hintColor
                                          : colors.onSurface,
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
                    SizedBox.square(
                      dimension: kMinInteractiveDimension,
                      child: IconButton(
                        padding: EdgeInsets.zero,
                        tooltip: '筛选',
                        onPressed: onFilter,
                        icon: Icon(
                          CupertinoIcons.slider_horizontal_3,
                          size: 20,
                          color: hasFilters ? colors.primary : colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
          ),
        ),
      ),
    );
  }

  Future<void> _openKeywordSheet(BuildContext context) async {
    final result = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            12,
            16,
            16 + MediaQuery.viewInsetsOf(sheetContext).bottom,
          ),
          child: TextFormField(
            initialValue: keyword,
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: _hint,
              prefixIcon: Icon(CupertinoIcons.search),
            ),
            onFieldSubmitted: (value) => Navigator.of(sheetContext).pop(value),
          ),
        ),
      ),
    );
    if (result != null && context.mounted) onKeywordChanged(result);
  }

  static String _sortLabel(SearchResultSortKey key) => switch (key) {
    SearchResultSortKey.defaultSort => '默认',
    SearchResultSortKey.site => '站点',
    SearchResultSortKey.size => '大小',
    SearchResultSortKey.seeders => '做种数',
    SearchResultSortKey.pubdate => '发布时间',
  };
}
