import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/sliver/sliver_reverse.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models_new/article/article_list/article.dart';
import 'package:PiliPlus/models_new/article/article_list/list.dart';
import 'package:PiliPlus/pages/article_list/controller.dart';
import 'package:PiliPlus/pages/article_list/widgets/item.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/ios/native_page_actions.dart';
import 'package:PiliPlus/utils/ios/native_tab_bar.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';

class ArticleListPage extends StatefulWidget {
  const ArticleListPage({super.key});

  @override
  State<ArticleListPage> createState() => _ArticleListPageState();
}

class _ArticleListPageState extends State<ArticleListPage> with GridMixin {
  final _controller = Get.put(
    ArticleListController(),
    tag: Get.parameters['id']!,
  );

  bool _reverse = false;
  late ColorScheme colorScheme;
  ModalRoute<dynamic>? _nativeRoute;
  final _scrollController = ScrollController();
  bool _nativeUpdateScheduled = false;
  bool _publishedScrollToTop = false;

  bool get _canScrollToTop => _scrollController.positions.any(
    (position) =>
        position.hasContentDimensions &&
        position.pixels - position.minScrollExtent > 40,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    colorScheme = ColorScheme.of(context);
    final route = ModalRoute.of(context);
    if (route != _nativeRoute) {
      if (_nativeRoute case final previous?) {
        IOSNativeTabBar.removePageActions(previous);
      }
      _nativeRoute = route;
    }
    if (_nativeRoute != null) _publishNativeActions();
  }

  @override
  void dispose() {
    if (_nativeRoute case final route?) {
      IOSNativeTabBar.removePageActions(route);
    }
    _scrollController.dispose();
    super.dispose();
  }

  void _scheduleNativeActions() {
    if (_nativeUpdateScheduled) return;
    _nativeUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _nativeUpdateScheduled = false;
      if (mounted && _nativeRoute != null) _publishNativeActions();
    });
  }

  void _publishNativeActions() {
    final route = _nativeRoute;
    if (route == null) return;
    _publishedScrollToTop = _canScrollToTop;
    IOSNativeTabBar.setPageActions(
      route: route,
      actions: [
        NativePageAction(
          id: 'sort',
          title: '排序方式',
          symbol: 'arrow.up.arrow.down',
          placement: 'topIndependent',
          menu: [
            NativePageMenuItem(
              id: 'sort:asc',
              title: '正序',
              symbol: !_reverse ? 'checkmark' : null,
            ),
            NativePageMenuItem(
              id: 'sort:desc',
              title: '倒序',
              symbol: _reverse ? 'checkmark' : null,
            ),
          ],
        ),
        const NativePageAction(
          id: 'openInBrowser',
          title: '浏览器打开',
          symbol: 'safari',
          placement: 'topIndependent',
        ),
        NativePageAction(
          id: 'scrollToTop',
          title: '回到顶部',
          visible: _publishedScrollToTop,
        ),
      ],
      onAction: _onNativeAction,
    );
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.vertical &&
        _canScrollToTop != _publishedScrollToTop) {
      _scheduleNativeActions();
    }
    return false;
  }

  Future<void> _scrollToTop() async {
    final positions = _scrollController.positions
        .where((position) => position.hasContentDimensions)
        .toList();
    await Future.wait(
      positions.map(
        (position) => position.animateTo(
          position.minScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        ),
      ),
    );
    if (mounted) _scheduleNativeActions();
  }

  Future<void> _onNativeAction(String id) async {
    if (!mounted || !(_nativeRoute?.isCurrent ?? false)) return;
    switch (id) {
      case 'sort:asc':
        if (_reverse) setState(() => _reverse = false);
      case 'sort:desc':
        if (!_reverse) setState(() => _reverse = true);
      case 'openInBrowser':
        PageUtils.inAppWebview(
          '${HttpString.baseUrl}/read/mobile-readlist/rl${_controller.id}',
        );
      case 'scrollToTop':
        await _scrollToTop();
    }
    if (mounted) _scheduleNativeActions();
  }

  @override
  Widget build(BuildContext context) {
    _scheduleNativeActions();
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: Material(
        child: refreshIndicator(
          onRefresh: _controller.onRefresh,
          child: CustomScrollView(
            controller: _scrollController,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              Obx(() => _buildHeader(_controller.list.value)),
              ViewSliverSafeArea.all(
                sliver: Obx(
                  () => _buildBody(_controller.loadingState.value),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget get gridSkeleton => SliverSafeArea(
    // 顶部按标题栏的位置算：iPhone Duo 展开竖屏时标题栏在状态栏那一行里
    top: false,
    sliver: SliverPadding(
      padding: .only(
        top:
            IOSNativeTabBar.appBarTop(
              context,
              safeTop: MediaQuery.viewPaddingOf(context).top,
            ) +
            kToolbarHeight +
            120,
      ),
      sliver: super.gridSkeleton,
    ),
  );

  Widget _buildBody(LoadingState<List<ArticleListItemModel>?> loadingState) {
    return switch (loadingState) {
      Loading() => gridSkeleton,
      Success(:final response) =>
        response != null && response.isNotEmpty
            ? SliverGridReverse.builder(
                gridDelegate: gridDelegate,
                itemBuilder: (context, index) =>
                    ArticleListItem(item: response[index]),
                itemCount: response.length,
                reverse: _reverse,
              )
            : HttpError(onReload: _controller.onReload),
      Error(:final errMsg) => HttpError(
        errMsg: errMsg,
        onReload: _controller.onReload,
      ),
    };
  }

  Widget _buildHeader(ArticleListInfo? item) {
    if (item == null) {
      return const SliverToBoxAdapter();
    }
    late final style = TextStyle(fontSize: 13, color: colorScheme.outline);
    late final divider = TextSpan(
      text: '  |  ',
      style: TextStyle(color: colorScheme.outlineVariant),
    );
    final hasNativeBack = IOSNativeTabBar.hasNativeBack(context);
    final hasNativeActions = IOSNativeTabBar.hasNativeActions(context);
    final isInnerPortrait = IOSNativeTabBar.isInnerPortraitMode(context);
    return SliverAppBar.medium(
      automaticallyImplyLeading: !hasNativeBack,
      leading: isInnerPortrait && hasNativeBack
          ? const SizedBox(width: 56)
          : null,
      title: Text(item.name!),
      pinned: true,
      expandedHeight: kToolbarHeight + 127,
      flexibleSpace: FlexibleSpaceBar(
        background: ViewSafeArea.only(
          left: true,
          minLeft: 12,
          minRight: 12,
          minBottom: 7,
          // 和标题栏对齐：iPhone Duo 展开竖屏时标题栏在状态栏那一行里
          minTop:
              IOSNativeTabBar.appBarTop(
                context,
                safeTop: MediaQuery.viewPaddingOf(context).top,
              ) +
              kToolbarHeight,
          child: Row(
            spacing: 10,
            crossAxisAlignment: .start,
            children: [
              if (item.imageUrl?.isNotEmpty == true)
                NetworkImgLayer(
                  width: 91,
                  height: 120,
                  src: item.imageUrl,
                  borderRadius: const .all(.circular(6)),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(
                      item.name!,
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: .bold,
                      ),
                    ),
                    if (_controller.author != null) ...[
                      const SizedBox(height: 10),
                      GestureDetector(
                        behavior: .opaque,
                        onTap: () => Get.toNamed(
                          '/member?mid=${_controller.author!.mid}',
                        ),
                        child: Row(
                          spacing: 8,
                          mainAxisSize: .min,
                          children: [
                            NetworkImgLayer(
                              width: 20,
                              height: 20,
                              type: .avatar,
                              src: _controller.author!.face,
                            ),
                            Flexible(child: Text(_controller.author!.name!)),
                          ],
                        ),
                      ),
                    ],
                    const Spacer(),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text:
                                '${NumUtils.numFormat(item.articlesCount)}篇专栏',
                          ),
                          divider,
                          TextSpan(
                            text: '${NumUtils.numFormat(item.words)}个字',
                          ),
                          divider,
                          TextSpan(
                            text: '${NumUtils.numFormat(item.read)}次阅读',
                          ),
                        ],
                        style: style,
                      ),
                    ),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text:
                                '${DateFormatUtils.dateFormat(item.updateTime)}更新',
                          ),
                          divider,
                          TextSpan(text: '文集号: ${item.id}'),
                        ],
                        style: style,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: hasNativeActions
          ? null
          : [
              PopupMenuButton<bool>(
                icon: _reverse
                    ? const Icon(MdiIcons.sortNumericDescending)
                    : const Icon(MdiIcons.sortNumericAscending),
                initialValue: _reverse,
                tooltip: '排序方式',
                onSelected: (value) => setState(() => _reverse = value),
                itemBuilder: (context) => const [
                  PopupMenuItem(value: false, child: Text('正序')),
                  PopupMenuItem(value: true, child: Text('倒序')),
                ],
              ),
              IconButton(
                tooltip: '浏览器打开',
                onPressed: () => PageUtils.inAppWebview(
                  '${HttpString.baseUrl}/read/mobile-readlist/rl${_controller.id}',
                ),
                icon: const Icon(Icons.open_in_browser_outlined, size: 19),
              ),
              const SizedBox(width: 10),
            ],
    );
  }
}
