import 'dart:convert';

import 'package:PiliPlus/common/widgets/dialog/export_import.dart';
import 'package:PiliPlus/common/widgets/disabled_icon.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/sliver_wrap.dart';
import 'package:PiliPlus/common/widgets/view_insets_safe_area.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/search/search_rcmd/data.dart';
import 'package:PiliPlus/pages/search/controller.dart';
import 'package:PiliPlus/pages/search/widgets/hot_keyword.dart';
import 'package:PiliPlus/pages/search/widgets/search_text.dart';
import 'package:PiliPlus/utils/em.dart' show Em;
import 'package:PiliPlus/utils/ios/native_tab_bar.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _tag = Utils.generateRandomString(6);
  late final SSearchController _searchController;
  late ThemeData theme;
  late bool isPortrait;
  int? _nativeSearchOwner;
  Route<dynamic>? _searchRoute;
  Worker? _uidWorker;
  late final Listenable _nativeChromeListenable = Listenable.merge([
    IOSNativeTabBar.enabledNotifier,
    IOSNativeTabBar.rightRailDevice,
    IOSNativeTabBar.innerPortrait,
    IOSNativeTabBar.nativeSearchBarBottom,
    IOSNativeTabBar.nativeTopChromeBottom,
    IOSNativeTabBar.nativeTopTabBarTop,
  ]);

  @override
  void initState() {
    super.initState();
    _searchController = Get.put(SSearchController(_tag), tag: _tag);
    _searchController.controller.addListener(_syncNativeSearchState);
    _searchController.onNativeFocusRequest = _requestNativeSearchFocus;
    _searchController.onNativeUnfocusRequest = _resignNativeSearchFocus;
    _uidWorker = ever(_searchController.showUidBtn, (_) {
      _syncNativeSearchState();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    theme = Theme.of(context);
    isPortrait = MediaQuery.isPortraitOf(context);
    final route = ModalRoute.of(context);
    if (route != null && !identical(route, _searchRoute)) {
      if (_nativeSearchOwner != null) {
        IOSNativeTabBar.unregisterSearchBar(_nativeSearchOwner!);
        _nativeSearchOwner = null;
      }
      _searchRoute = route;
      if (IOSNativeTabBar.isAvailable) {
        _nativeSearchOwner = IOSNativeTabBar.registerSearchBar(
          route: route,
          editable: true,
          text: _searchController.controller.text,
          hintText: _searchController.hintText ?? '搜索',
          showUid: _searchController.showUidBtn.value,
          autoFocus: true,
          onChanged: (value) {
            if (_searchController.controller.text != value) {
              _searchController.controller.text = value;
            }
            _searchController.onChange(value);
          },
          onSubmitted: (value) {
            if (_searchController.controller.text != value) {
              _searchController.controller.text = value;
            }
            _searchController.validateUid();
            _searchController.submit();
          },
          onCleared: () {
            _searchController.onClear();
          },
          onUidTap: () {
            final text = _searchController.controller.text;
            if (text.isNotEmpty) {
              _resignNativeSearchFocus();
              Get.toNamed('/member?mid=$text');
            }
          },
        );
      }
    }
  }

  void _syncNativeSearchState() {
    final owner = _nativeSearchOwner;
    if (owner == null) return;
    IOSNativeTabBar.updateSearchBar(
      owner,
      text: _searchController.controller.text,
      hintText: _searchController.hintText ?? '搜索',
      showUid: _searchController.showUidBtn.value,
    );
  }

  void _requestNativeSearchFocus() {
    final owner = _nativeSearchOwner;
    if (owner == null) return;
    IOSNativeTabBar.updateSearchBar(
      owner,
      text: _searchController.controller.text,
      showUid: _searchController.showUidBtn.value,
      requestFocus: true,
    );
  }

  void _resignNativeSearchFocus() {
    final owner = _nativeSearchOwner;
    if (owner == null) return;
    IOSNativeTabBar.updateSearchBar(owner, resignFocus: true);
  }

  @override
  void dispose() {
    _uidWorker?.dispose();
    _searchController.controller.removeListener(_syncNativeSearchState);
    if (_searchController.onNativeFocusRequest == _requestNativeSearchFocus) {
      _searchController.onNativeFocusRequest = null;
    }
    if (_searchController.onNativeUnfocusRequest == _resignNativeSearchFocus) {
      _searchController.onNativeUnfocusRequest = null;
    }
    if (_nativeSearchOwner != null) {
      IOSNativeTabBar.unregisterSearchBar(_nativeSearchOwner!);
      _nativeSearchOwner = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _nativeChromeListenable,
      builder: (context, _) {
        final useNativeGlassSearch = IOSNativeTabBar.usesDuoGlassChrome;
        final trending = _searchController.enableTrending
            ? _buildHotSearch(useNativeGlassSearch: useNativeGlassSearch)
            : null;
        final rcmd = _searchController.enableSearchRcmd
            ? _buildHotSearch(
                isTrending: false,
                useNativeGlassSearch: useNativeGlassSearch,
              )
            : null;

        final topClearance = useNativeGlassSearch
            ? IOSNativeTabBar.nativeSearchBarClearance(
                context,
                extraSpacing: 12,
              )
            : 0.0;
        final history = _buildHistory(
          useNativeGlassSearch: useNativeGlassSearch,
        );

        return SimpleScaffold(
          appBar: useNativeGlassSearch ? null : _buildAppBar,
          body: ViewSafeArea.horizontal(
            child: ViewInsetsSafeArea(
              child: CustomScrollView(
                slivers: [
                  if (topClearance > 0)
                    SliverToBoxAdapter(child: SizedBox(height: topClearance)),
                  if (_searchController.searchSuggestion) _buildSearchSuggest(),
                  if (isPortrait) ...[
                    ?trending,
                    history,
                    ?rcmd,
                  ] else if (trending != null || rcmd != null)
                    SliverCrossAxisGroup(
                      slivers: [
                        SliverMainAxisGroup(slivers: [?trending, ?rcmd]),
                        history,
                      ],
                    )
                  else
                    history,
                  const ViewSliverSafeArea.bottom(),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  PreferredSizeWidget get _buildAppBar => AppBar(
    automaticallyImplyLeading: true,
    shape: Border(
      bottom: BorderSide(
        color: theme.dividerColor.withValues(alpha: 0.08),
        width: 1,
      ),
    ),
    actions: [
      Obx(
        () => _searchController.showUidBtn.value
            ? IconButton(
                tooltip: 'UID搜索用户',
                icon: const Icon(Icons.person_outline, size: 22),
                onPressed: () => Get.toNamed(
                  '/member?mid=${_searchController.controller.text}',
                ),
              )
            : const SizedBox.shrink(),
      ),
      IconButton(
        tooltip: '清空',
        icon: const Icon(Icons.clear, size: 22),
        onPressed: _searchController.onClear,
      ),
      IconButton(
        tooltip: '搜索',
        onPressed: _searchController.submit,
        icon: const Icon(Icons.search, size: 22),
      ),
      const SizedBox(width: 10),
    ],
    title: TextField(
      autofocus: true,
      focusNode: _searchController.searchFocusNode,
      controller: _searchController.controller,
      textInputAction: TextInputAction.search,
      onChanged: _searchController.onChange,
      decoration: InputDecoration(
        visualDensity: .standard,
        hintText: _searchController.hintText ?? '搜索',
        border: InputBorder.none,
      ),
      onSubmitted: (value) => _searchController.submit(),
    ),
  );

  Widget _buildSearchSuggest() {
    return Obx(() {
      final list = _searchController.searchSuggestList;
      return list.isNotEmpty &&
              list.first.term != null &&
              _searchController.controller.text != ''
          ? SliverList.list(
              children: list
                  .map(
                    (item) => InkWell(
                      borderRadius: const .all(.circular(4)),
                      onTap: () => _searchController.onClickKeyword(
                        item.term!,
                        clearSuggest: false,
                      ),
                      child: Padding(
                        padding: const .only(left: 20, top: 9, bottom: 9),
                        child: Text.rich(
                          TextSpan(
                            children: Em.regTitle(item.textRich)
                                .map(
                                  (e) => TextSpan(
                                    text: e.text,
                                    style: e.isEm
                                        ? TextStyle(
                                            fontWeight: .bold,
                                            color: theme.colorScheme.primary,
                                          )
                                        : null,
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            )
          : const SliverToBoxAdapter();
    });
  }

  Widget _buildHotSearch({
    bool isTrending = true,
    bool useNativeGlassSearch = false,
  }) {
    final text = Text(
      isTrending ? '大家都在搜' : '搜索发现',
      strutStyle: const StrutStyle(leading: 0, height: 1),
      style: theme.textTheme.titleMedium!.copyWith(
        height: 1,
        fontWeight: .bold,
      ),
    );
    final outline = theme.colorScheme.outline;
    final secondary = theme.colorScheme.secondary;
    final style = TextStyle(height: 1, fontSize: 13, color: outline);
    return SliverPadding(
      padding: .fromLTRB(
        10,
        !isTrending && (isPortrait || _searchController.enableTrending)
            ? 4
            : useNativeGlassSearch
            ? 8
            : 25,
        4,
        25,
      ),
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverPadding(
            padding: const .fromLTRB(6, 0, 6, 6),
            sliver: SliverToBoxAdapter(
              child: Row(
                mainAxisAlignment: .spaceBetween,
                children: [
                  isTrending
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            text,
                            const SizedBox(width: 14),
                            TextButton(
                              style: const ButtonStyle(
                                visualDensity: .compact,
                                tapTargetSize: .shrinkWrap,
                                padding: WidgetStatePropertyAll(
                                  .symmetric(horizontal: 10),
                                ),
                              ),
                              onPressed: () => Get.toNamed('/searchTrending'),
                              child: Row(
                                children: [
                                  Text(
                                    '完整榜单',
                                    strutStyle: const StrutStyle(
                                      leading: 0,
                                      height: 1,
                                    ),
                                    style: style,
                                  ),
                                  Icon(
                                    size: 18,
                                    Icons.keyboard_arrow_right,
                                    color: outline,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      : text,
                  TextButton.icon(
                    style: const ButtonStyle(
                      visualDensity: .compact,
                      tapTargetSize: .shrinkWrap,
                      padding: WidgetStatePropertyAll(
                        .symmetric(horizontal: 10),
                      ),
                    ),
                    onPressed: isTrending
                        ? _searchController.queryTrendingList
                        : _searchController.queryRecommendList,
                    icon: Icon(
                      Icons.refresh_outlined,
                      size: 18,
                      color: secondary,
                    ),
                    label: Text(
                      '刷新',
                      strutStyle: const StrutStyle(leading: 0, height: 1),
                      style: TextStyle(height: 1, color: secondary),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Obx(
            () => _buildHotKey(
              isTrending
                  ? _searchController.trendingState.value
                  : _searchController.recommendData.value,
              isTrending,
            ),
          ),
        ],
      ),
    );
  }

  late final mainAxisExtent = 16 + MediaQuery.textScalerOf(context).scale(14);
  Widget _buildHistory({bool useNativeGlassSearch = false}) {
    return Obx(() {
      final list = _searchController.historyList;
      if (list.isEmpty) {
        return const SliverToBoxAdapter();
      }
      final secondary = theme.colorScheme.secondary;
      return SliverPadding(
        padding: .fromLTRB(
          10,
          !isPortrait
              ? useNativeGlassSearch
                    ? 8
                    : 25
              : _searchController.enableTrending
              ? 0
              : 6,
          6,
          25,
        ),
        sliver: SliverMainAxisGroup(
          slivers: [
            SliverPadding(
              padding: const .fromLTRB(6, 0, 6, 6),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Text(
                      '搜索历史',
                      strutStyle: const StrutStyle(leading: 0, height: 1),
                      style: theme.textTheme.titleMedium!.copyWith(
                        height: 1,
                        fontWeight: .bold,
                      ),
                    ),
                    const SizedBox(width: 12),
                    _recordBtn,
                    _exportBtn,
                    const Spacer(),
                    TextButton.icon(
                      style: const ButtonStyle(
                        visualDensity: .compact,
                        tapTargetSize: .shrinkWrap,
                        padding: WidgetStatePropertyAll(
                          .symmetric(horizontal: 10),
                        ),
                      ),
                      onPressed: _searchController.onClearHistory,
                      icon: Icon(
                        Icons.clear_all_outlined,
                        size: 18,
                        color: secondary,
                      ),
                      label: Text(
                        '清空',
                        style: TextStyle(height: 1, color: secondary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverFixedWrap(
              mainAxisExtent: mainAxisExtent,
              spacing: 8,
              runSpacing: 8,
              delegate: SliverChildBuilderDelegate(
                addAutomaticKeepAlives: false,
                addRepaintBoundaries: false,
                childCount: list.length,
                (context, index) => SearchText(
                  text: list[index],
                  onTap: _searchController.onClickKeyword,
                  onLongPress: _searchController.onLongSelect,
                  height: 1,
                  maxLines: 1,
                  fontSize: 14,
                  overflow: .ellipsis,
                  padding: const .fromLTRB(11, 8, 11, 0),
                ),
              ),
            ),
          ],
        ),
      );
    });
  }

  Widget get _recordBtn => Obx(() {
    bool enable = _searchController.recordSearchHistory.value;
    return IconButton(
      iconSize: 22,
      tooltip: enable ? '记录搜索' : '无痕搜索',
      icon: DisabledIcon(
        disable: !enable,
        child: Icon(
          Icons.history,
          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
        ),
      ),
      style: const ButtonStyle(
        visualDensity: .comfortable,
        tapTargetSize: .shrinkWrap,
        padding: WidgetStatePropertyAll(.zero),
      ),
      onPressed: () {
        enable = !enable;
        _searchController.recordSearchHistory.value = enable;
        GStorage.setting.put(SettingBoxKey.recordSearchHistory, enable);
      },
    );
  });

  Widget get _exportBtn => IconButton(
    iconSize: 22,
    tooltip: '导入/导出历史记录',
    icon: Icon(
      Icons.import_export_outlined,
      color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.8),
    ),
    style: const ButtonStyle(
      visualDensity: .comfortable,
      tapTargetSize: .shrinkWrap,
      padding: WidgetStatePropertyAll(.zero),
    ),
    onPressed: () => showImportExportDialog<List>(
      context,
      title: '历史记录',
      localFileName: () => 'search',
      onExport: () => jsonEncode(_searchController.historyList),
      onImport: (json) {
        final list = List<String>.from(json);
        _searchController.historyList.value = list;
        GStorage.historyWord.put('cacheList', list);
      },
    ),
  );

  Widget _buildHotKey(
    LoadingState<SearchRcmdData> loadingState,
    bool isTrending,
  ) {
    return switch (loadingState) {
      Success(:final response) when (response.list?.isNotEmpty ?? false) =>
        SliverHotKeyword(
          hotSearchList: response.list!,
          onClick: _searchController.onClickKeyword,
        ),
      Error(:final errMsg) => HttpError(
        safeArea: false,
        errMsg: errMsg,
        onReload: isTrending
            ? _searchController.queryTrendingList
            : _searchController.queryRecommendList,
      ),
      Loading() when isTrending => SliverToBoxAdapter(
        child: IgnorePointer(
          child: Opacity(
            opacity: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int i = 0; i < 5; i++) ...[
                  if (i > 0) const SizedBox(height: 0.4),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(6, 5, 0, 5),
                    child: Text(
                      ' ',
                      maxLines: 1,
                      style: TextStyle(fontSize: 14),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      _ => const SliverToBoxAdapter(),
    };
  }
}
