import 'package:PiliPlus/common/widgets/rail_page_view.dart';
import 'package:PiliPlus/common/widgets/native_comment_button.dart';
import 'package:PiliPlus/common/widgets/appbar/rail_floating_app_bar.dart';

import 'dart:async' show Timer;
import 'dart:math' as math;

import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/button/style.dart';
import 'package:PiliPlus/common/widgets/flutter/dyn_tab_bar.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/flutter/text_field/controller.dart';
import 'package:PiliPlus/common/widgets/gesture/horizontal_drag_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/icon/custom_icons.dart';
import 'package:PiliPlus/common/widgets/pair.dart';
import 'package:PiliPlus/common/widgets/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/scaffold/mini_scaffold.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/scroll_behavior.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart'
    show ReloadScrollPhysics, platformAlwaysClampingPhysics;
import 'package:PiliPlus/common/widgets/sliver/sliver_floating_header.dart';
import 'package:PiliPlus/common/widgets/sliver/sliver_pinned_gap.dart';
import 'package:PiliPlus/common/widgets/sliver/sliver_to_box_adapter.dart';
import 'package:PiliPlus/common/widgets/tap_region_surface.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/dynamics.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/reply/reply_option_type.dart';
import 'package:PiliPlus/models/dynamics/result.dart';
import 'package:PiliPlus/pages/common/dyn/common_dyn_page.dart';
import 'package:PiliPlus/pages/common/dyn/dyn_layout.dart';
import 'package:PiliPlus/pages/common/dyn/like_list/controller.dart';
import 'package:PiliPlus/pages/common/dyn/like_list/view.dart';
import 'package:PiliPlus/pages/common/dyn/repost_list/controller.dart';
import 'package:PiliPlus/pages/common/dyn/repost_list/view.dart';
import 'package:PiliPlus/pages/dynamics/widgets/author_panel.dart';
import 'package:PiliPlus/pages/dynamics/widgets/dynamic_panel.dart';
import 'package:PiliPlus/pages/dynamics_create/view.dart';
import 'package:PiliPlus/pages/dynamics_detail/controller.dart';
import 'package:PiliPlus/pages/dynamics_repost/view.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/ios/native_page_actions.dart';
import 'package:PiliPlus/utils/ios/native_tab_bar.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/reply_scheme_helper.dart';
import 'package:PiliPlus/utils/request_utils.dart';
import 'package:PiliPlus/utils/share_utils.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 切换横竖屏前的滚动位置，见 [_DynamicDetailPageState._saveOffsets]
typedef _Offsets = ({
  /// 正文
  double body,

  /// [tab] 标签页的列表（评论、转发、赞）
  double list,
  int tab,

  /// 记下 [list] 时列表的内容，换了排序或刷新后就不是同一份了
  Object? data,

  /// 正在看的是列表，不是正文。竖屏时两者在同一列里，只能看到一个
  bool showList,
});

class DynamicDetailPage extends StatefulWidget {
  const DynamicDetailPage({super.key});

  @override
  State<DynamicDetailPage> createState() => _DynamicDetailPageState();
}

class _DynamicDetailPageState extends CommonDynPageMultiState<DynamicDetailPage>
    with DynReplyLocateStateMixin {
  late final TabController tabController;
  @override
  late final DynamicDetailController controller;
  late final DynRepostController _repostController;
  late final DynLikeController _likeController;

  late final RxBool _isRefreshing = false.obs;

  void _stopRefresh() {
    if (!mounted) return;
    _isRefreshing.value = false;
  }

  void _onRefresh(Future<void> future) {
    _isRefreshing.value = true;
    future.whenComplete(_stopRefresh);
  }

  @override
  dynamic get arguments => {'item': controller.dynItem};

  @override
  void initState() {
    super.initState();
    tabController = TabController(
      length: DynType.values.length,
      initialIndex: DynType.reply.index,
      vsync: this,
    );

    final args = Get.arguments;
    final item = args['item'] as DynamicItemModel;
    final id = item.idStr.toString();
    if (args['viewComment'] == true || args.containsKey(rootRpIdKey)) {
      WidgetsBinding.instance.addPostFrameCallback(_jumpToComment);
    }
    final stat = item.modules.moduleStat;
    controller = Get.putOrFind<DynamicDetailController>(
      () => DynamicDetailController(count: stat?.comment?.count ?? -1),
      tag: id,
    );
    _repostController = Get.putOrFind<DynRepostController>(
      () => DynRepostController(id, count: stat?.forward?.count ?? -1),
      tag: id,
    );
    _likeController = Get.putOrFind<DynLikeController>(
      () => DynLikeController(id, count: stat?.like?.count ?? -1),
      tag: id,
    );
    _nativeWorkers.addAll([
      ever(controller.count, (_) => _scheduleNativeActions()),
      ever(controller.replyMetadataReady, (_) => _scheduleNativeActions()),
    ]);
    tabController.addListener(_scheduleNativeActions);
  }

  /// 正文所在的列表：竖屏时是 NestedScrollView 的外层，横屏时是左栏
  ScrollableState? _scrollable;
  ModalRoute<dynamic>? _nativeRoute;
  final _pageScroll = ScrollController();
  final _horizontalReplyScroll = ScrollController();
  final _horizontalRepostScroll = ScrollController();
  final _horizontalLikeScroll = ScrollController();
  final _nestedScrollKey = GlobalKey<NestedScrollViewState>();
  final _portraitTabs = <DynType, ScrollableState>{};
  final List<Worker> _nativeWorkers = [];
  bool _nativeUpdateScheduled = false;
  bool _publishedScrollToTop = false;

  /// 转发数、点赞状态变了，底部操作栏据此重建
  final _statVersion = ValueNotifier(0);

  Iterable<ScrollPosition> get _visibleScrollPositions =>
      _scrollPositionsForLayout(isPortrait);

  Iterable<ScrollPosition> _scrollPositionsForLayout(bool portrait) sync* {
    yield* _pageScroll.positions;
    final tab = DynType.values[tabController.index];
    if (portrait) {
      final inner = _nestedScrollKey.currentState?.innerController.positions;
      final scrollable = _portraitTabs[tab];
      if (scrollable != null &&
          scrollable.mounted &&
          inner?.contains(scrollable.position) == true) {
        yield scrollable.position;
      } else if (inner?.length == 1) {
        yield inner!.single;
      }
    } else {
      yield* switch (tab) {
        .repost => _horizontalRepostScroll.positions,
        .reply => _horizontalReplyScroll.positions,
        .like => _horizontalLikeScroll.positions,
      };
    }
  }

  bool get _canScrollToTop => _visibleScrollPositions.any(
    (position) =>
        position.hasContentDimensions &&
        position.pixels - position.minScrollExtent > 40,
  );

  // 竖屏时正文是 NestedScrollView 的头部，横屏时是左栏单独的列表，切换时整个
  // 重建，滚动位置要自己带过去（iPhone Duo 开合、旋转）

  bool? _wasPortrait;

  /// 横屏时最后滚动的是不是右栏
  bool _listScrolledLast = false;

  _Offsets? _offsets;

  /// [_offsets] 还没有用到新的布局上
  bool _offsetsPending = false;

  /// 这次竖屏时看过正文、看过列表。没看过的那个，转横屏时回到上次横屏的位置
  bool _bodySeen = true;
  bool _listSeen = true;

  /// 当前标签页的列表。楼中楼面板用自己的控制器，不在这里面
  ScrollPosition? _listPosition(ScrollPosition body, bool portrait) =>
      _scrollPositionsForLayout(portrait)
          .where(
            (position) => position != body && position.hasContentDimensions,
          )
          .firstOrNull;

  Object? _listData(int tab) => switch (DynType.values[tab]) {
    .repost => _repostController.loadingState.value.dataOrNull,
    .reply => controller.loadingState.value.dataOrNull,
    .like => _likeController.loadingState.value.dataOrNull,
  };

  /// 竖屏时正文没滚完就是在看正文，滚完了就是在看列表
  bool _onPortraitScroll(ScrollUpdateNotification notification) {
    final body = _scrollable?.position;
    if (notification.metrics.axis == .vertical &&
        body != null &&
        body.hasContentDimensions) {
      if (body.extentAfter < 1) {
        _listSeen = true;
      } else {
        _bodySeen = true;
      }
    }
    return false;
  }

  /// 在布局切换之前调用，此时还是旧的列表
  void _saveOffsets(bool wasPortrait) {
    // 被别的页面盖住，上次的还没恢复，现在的位置无效
    if (_offsetsPending) return;
    final body = _scrollable?.position;
    if (body == null || !body.hasContentDimensions) return;
    final tab = tabController.index;
    final data = _listData(tab);
    final list = _listPosition(body, wasPortrait)?.pixels ?? 0;
    if (wasPortrait) {
      // 正文没滚完时列表总在顶部，滚到列表时正文总在末尾；竖屏时没看过的那个
      // 沿用上次横屏时的位置
      final last = _offsets;
      final showList = list > 0 && body.extentAfter < 1;
      _offsets = (
        body: last == null || _bodySeen ? body.pixels : last.body,
        list:
            last == null ||
                _listSeen ||
                last.tab != tab ||
                !identical(last.data, data)
            ? list
            : last.list,
        tab: tab,
        data: data,
        showList: showList,
      );
      _listScrolledLast = showList;
    } else {
      _offsets = (
        body: body.pixels,
        list: list,
        tab: tab,
        data: data,
        showList: list > 0 && _listScrolledLast,
      );
    }
    _offsetsPending = true;
    _restoreOffsets();
  }

  void _restoreOffsets() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final body = _scrollable?.position;
      if (body == null ||
          !body.hasContentDimensions ||
          !TickerMode.getValuesNotifier(context).value.enabled) {
        // 被别的页面盖住，不排版或按切换前的大小排版，等露出来再恢复
        _restoreOffsets();
        return;
      }
      _offsetsPending = false;
      final offsets = _offsets!;
      final list = offsets.tab == tabController.index
          ? _listPosition(body, isPortrait)
          : null;
      // 竖屏时只恢复正在看的那个
      final restoreList = list != null && (!isPortrait || offsets.showList);
      if (!isPortrait || !restoreList) {
        body.jumpTo(math.min(offsets.body, body.maxScrollExtent));
      }
      // 竖屏时 NestedScrollView 会先把正文滚到底。竖屏的位置 Flutter 自己存过，
      // 换到横屏时往往已经在那里了
      if (restoreList && list.pixels != offsets.list) {
        list.jumpTo(offsets.list);
      }
      // 转到竖屏后，从正在看的那个开始算
      _bodySeen = !restoreList;
      _listSeen = restoreList;
    });
  }

  @override
  bool onNotification(UserScrollNotification notification) {
    if (!isPortrait && notification.metrics.axis == .vertical) {
      _listScrolledLast =
          notification.context?.findAncestorStateOfType<ScrollableState>() !=
          _scrollable;
    }
    return super.onNotification(notification);
  }

  @override
  void dispose() {
    _scrollable = null;
    if (_nativeRoute case final route?) {
      IOSNativeTabBar.removePageActions(route);
    }
    for (final worker in _nativeWorkers) {
      worker.dispose();
    }
    _pageScroll.dispose();
    _horizontalReplyScroll.dispose();
    _horizontalRepostScroll.dispose();
    _horizontalLikeScroll.dispose();
    tabController.removeListener(_scheduleNativeActions);
    _statVersion.dispose();
    tabController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_wasPortrait case final wasPortrait? when wasPortrait != isPortrait) {
      _saveOffsets(wasPortrait);
    }
    _wasPortrait = isPortrait;
    final route = ModalRoute.of(context);
    if (route != _nativeRoute) {
      if (_nativeRoute case final previous?) {
        IOSNativeTabBar.removePageActions(previous);
      }
      _nativeRoute = route;
    }
    if (_nativeRoute != null) _publishNativeActions();
  }

  void _onStatChanged() {
    if (!mounted) return;
    _statVersion.value++;
    _scheduleNativeActions();
  }

  void _scheduleNativeActions() {
    if (_nativeUpdateScheduled) return;
    _nativeUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _nativeUpdateScheduled = false;
      if (mounted && _nativeRoute != null) _publishNativeActions();
    });
  }

  String? _countLabel(int? value) =>
      value == null || value < 0 ? null : NumUtils.compactCount(value);

  AuthorPanel _buildAuthorPanel() => AuthorPanel(
    item: controller.dynItem,
    isDetail: true,
    onSetPubSetting: controller.onSetPubSetting,
    onEdit: _onEdit,
    onSetReplySubject: controller.onSetReplySubject,
  );

  void _publishNativeActions() {
    final route = _nativeRoute;
    if (route == null) return;
    final stat = controller.dynItem.modules.moduleStat;
    final moreMenu = _buildAuthorPanel().nativeMoreMenuItems(
      includeShare: !controller.showDynActionBar,
    );
    _publishedScrollToTop = _canScrollToTop;
    IOSNativeTabBar.setPageActions(
      route: route,
      actions: [
        if (moreMenu.isNotEmpty)
          NativePageAction(
            id: 'more',
            title: '更多',
            symbol: 'ellipsis',
            placement: 'topIndependent',
            menu: moreMenu,
          ),
        if (!isPortrait)
          const NativePageAction(
            id: 'splitRatio',
            title: '页面比例调节',
            symbol: 'rectangle.split.2x1',
            placement: 'topIndependent',
          ),
        NativePageAction(
          id: 'scrollToTop',
          title: '回到顶部',
          visible: _publishedScrollToTop,
        ),
        if (controller.showDynActionBar) ...[
          NativePageAction(
            id: 'like',
            title: '点赞',
            count: _countLabel(stat?.like?.count),
            selected: stat?.like?.status ?? false,
            selectedColor: colorScheme.primary.toARGB32(),
          ),
          NativePageAction(
            id: 'comment',
            title: '查看评论',
            count: _countLabel(
              controller.count.value >= 0
                  ? controller.count.value
                  : stat?.comment?.count,
            ),
          ),
          NativePageAction(
            id: 'repost',
            title: '转发',
            enabled: controller.replyMetadataReady.value,
            count: _countLabel(stat?.forward?.count),
          ),
          const NativePageAction(id: 'share', title: '分享'),
        ],
      ],
      onAction: _onNativeAction,
    );
  }

  bool _onPageScroll(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.vertical &&
        _canScrollToTop != _publishedScrollToTop) {
      _scheduleNativeActions();
    }
    return false;
  }

  Future<void> _scrollToTop() async {
    final positions =
        (isPortrait ? _pageScroll.positions : _visibleScrollPositions)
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
    if (id.startsWith('more:')) {
      await _buildAuthorPanel().runMoreMenuAction(context, id);
      if (mounted) _scheduleNativeActions();
      return;
    }
    switch (id) {
      case 'splitRatio':
        showRatioDialog();
      case 'scrollToTop':
        await _scrollToTop();
      case 'repost':
        _repost();
      case 'share':
        _share();
      case 'comment':
        _jumpToComment();
      case 'like':
        await _like();
    }
    if (mounted) _scheduleNativeActions();
  }

  void _repost() {
    final dynItem = controller.dynItem;
    final forward = dynItem.modules.moduleStat?.forward;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => RepostPanel(
        item: dynItem,
        onSuccess: () {
          if (forward != null) {
            forward.count = (forward.count ?? 0) + 1;
            _onStatChanged();
          }
        },
        replyInfo: (oid: controller.oid, replyType: controller.replyType),
        mentionItem: dynItem.modules.moduleAuthor?.mentionItem,
      ),
    );
  }

  void _share() => ShareUtils.shareText(
    '${HttpString.opusBaseUrl}/${controller.dynItem.idStr}',
  );

  Future<void> _like() => RequestUtils.onLikeDynamic(
    controller.dynItem,
    controller.dynItem.modules.moduleStat?.like?.status ?? false,
    _onStatChanged,
  );

  @override
  Widget build(BuildContext context) {
    _scheduleNativeActions();
    final isInnerPortrait = IOSNativeTabBar.isInnerPortraitMode(context);
    final overlayHeader =
        (RailViewportScope.of(context)?.normalizedTop ?? false) ||
        isInnerPortrait;
    return NotificationListener<ScrollNotification>(
      onNotification: _onPageScroll,
      child: SelectionTapRegionSurface(
        isScrolling: () => _scrollable?.shouldIgnorePointer ?? false,
        child: SimpleScaffold(
          overlayAppBar: overlayHeader,
          appBar: Obx(
            () => RailFloatingAppBar(
              overlay: overlayHeader,
              visible: controller.showTitle.value,
              child: _buildAppBar(overlayHeader),
            ),
          ),
          body: ViewSafeArea.horizontal(
            child: Padding(
              padding: isInnerPortrait
                  ? EdgeInsets.only(
                      top: math.max(
                        0.0,
                        IOSNativeTabBar.nativeTopChromeClearance(context) -
                            MediaQuery.paddingOf(context).top,
                      ),
                    )
                  : EdgeInsets.zero,
              child: fabAnimWrapper(
                child: isPortrait ? _buildPortrait() : _buildHorizontal(),
              ),
            ),
          ),
          fab: CommentFabTransition(
            position: fabAnimation,
            child: IOSNativeTabBar.usesDuoGlassChrome
                ? fabButton
                : _buildBottom(),
          ),
        ),
      ),
    );
  }

  void _onEdit() {
    final item = controller.dynItem;
    List<RichTextItem>? items;
    final moduleDynamic = item.modules.moduleDynamic;
    final desc = moduleDynamic?.desc;
    final opus = moduleDynamic?.major?.opus;

    Pair<int, String>? topic;
    if (moduleDynamic?.topic case final t?) {
      try {
        topic = Pair(first: t.id!, second: t.name!);
      } catch (_) {
        if (kDebugMode) rethrow;
      }
    }

    final richTextNodes = desc?.richTextNodes ?? opus?.summary?.richTextNodes;
    if (richTextNodes != null && richTextNodes.isNotEmpty) {
      items = <RichTextItem>[];
      final buffer = StringBuffer();
      try {
        for (final e in richTextNodes) {
          if (e.type == 'RICH_TEXT_NODE_TYPE_EMOJI') {
            items.add(
              RichTextItem(
                text: Style.placeHolder,
                rawText: e.origText,
                type: .emoji,
                range: TextRange(
                  start: buffer.length,
                  end: buffer.length + Style.placeHolder.length,
                ),
                emote: Emote(
                  url: e.emoji!.url!,
                  width: 22,
                ),
              ),
            );
            buffer.write(Style.placeHolder);
            continue;
          }
          final range = TextRange(
            start: buffer.length,
            end: buffer.length + e.origText!.length,
          );
          final item = switch (e.type) {
            'RICH_TEXT_NODE_TYPE_AT' => RichTextItem(
              text: e.origText!,
              type: .at,
              range: range,
              id: e.rid,
            ),
            'RICH_TEXT_NODE_TYPE_BV' ||
            'RICH_TEXT_NODE_TYPE_TOPIC' ||
            'RICH_TEXT_NODE_TYPE_LOTTERY' ||
            'RICH_TEXT_NODE_TYPE_VIEW_PICTURE' => RichTextItem(
              text: e.origText!,
              type: .common,
              range: range,
              id: e.rid,
            ),
            'RICH_TEXT_NODE_TYPE_VOTE' => RichTextItem(
              text: e.origText!,
              type: .vote,
              range: range,
              id: e.rid,
            ),
            _ => RichTextItem(
              text: e.origText!,
              range: range,
            ),
          };
          items.add(item);
          buffer.write(e.origText!);
        }

        bool isValid = true;
        int cursor = 0;
        for (final e in items) {
          final range = e.range;
          if (range.start == cursor) {
            cursor = range.end;
          } else {
            isValid = false;
            break;
          }
        }
        assert(isValid);
      } catch (e) {
        if (kDebugMode) rethrow;
      }
    } else {
      final text = desc?.text ?? opus?.summary?.text;
      if (text != null && text.isNotEmpty) {
        items = [
          RichTextItem.fromStart(text),
        ];
      }
    }
    ReplyOptionType? replyOption;
    if (controller.loadingState.value case Error(:final code)) {
      if (code == 12061 || code == 12002) {
        replyOption = .close;
      }
    }
    CreateDynPanel.onCreateDyn(
      context,
      title: opus?.title,
      items: items,
      pics: opus?.pics,
      topic: topic,
      replyOption: replyOption ?? .allow,
      isPrivate: item.modules.moduleAuthor?.badgeText != null,
      editConfig: (
        dynId: item.idStr,
        repostDynId: item.orig?.idStr,
      ),
      onSuccess: () {
        Timer(
          const Duration(milliseconds: 500),
          () async {
            if (!mounted) return;
            final res = await DynamicsHttp.dynamicDetail(id: item.idStr);
            if (res case Success(:final response)) {
              if (mounted) {
                controller.dynItem = response;
                setState(() {});
              }
            }
          },
        );
      },
    );
  }

  PreferredSizeWidget _buildAppBar(bool overlayHeader) {
    final hasNativeActions = IOSNativeTabBar.hasNativeActions(context);
    final hasNativeBack = IOSNativeTabBar.hasNativeBack(context);
    final isInnerPortrait = IOSNativeTabBar.isInnerPortraitMode(context);
    if (overlayHeader) {
      if (isInnerPortrait) {
        final rowTop = IOSNativeTabBar.innerPortraitRowTop(context);
        final barHeight = math.max(
          IOSNativeTabBar.nativeTopChromeClearance(context),
          rowTop + 48.0,
        );
        final titleInsets = IOSNativeTabBar.innerPortraitDetailTitleInsets(
          context,
        );
        return PreferredSize(
          preferredSize: Size.fromHeight(barHeight),
          child: SizedBox(
            height: barHeight,
            child: Material(
              color: colorScheme.surface,
              child: Padding(
                padding: EdgeInsets.only(
                  top: rowTop,
                  left: titleInsets.left,
                  right: titleInsets.right,
                  bottom: 12,
                ),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _buildAuthorPanel(),
                ),
              ),
            ),
          ),
        );
      }
      final topInset = MediaQuery.paddingOf(context).top;
      final horizontalPad = railPageInsets(
        context,
        const EdgeInsets.symmetric(horizontal: 12),
      );
      final author = Padding(
        padding: EdgeInsets.only(
          left: horizontalPad.left,
          right: horizontalPad.right,
          top: topInset + 12,
          bottom: 8,
        ),
        child: _buildAuthorPanel(),
      );
      return PreferredSize(
        preferredSize: Size.fromHeight(topInset + 60),
        child: ViewSafeArea.horizontal(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxWidth = constraints.maxWidth;
              final double dynPadding;
              final double colWidth;
              if (isPortrait) {
                dynPadding = math.max(maxWidth / 2 - Grid.smallCardWidth, 0.0);
                colWidth = maxWidth - 2 * dynPadding;
              } else {
                dynPadding = 0.0;
                colWidth = maxWidth * controller.ratio;
              }
              final headerBar = Material(
                color: colorScheme.surface,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: EdgeInsets.only(left: dynPadding),
                    child: SizedBox(width: colWidth, child: author),
                  ),
                ),
              );
              if (isPortrait) {
                return headerBar;
              }
              // In inner landscape split mode, cover only the left dynamic
              // column so the right comment tab bar stays visible and clickable.
              return Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: dynPadding + colWidth,
                  child: headerBar,
                ),
              );
            },
          ),
        ),
      );
    }
    return AppBar(
      automaticallyImplyLeading: !hasNativeBack,
      titleSpacing: hasNativeBack ? 0 : null,
      title: Padding(
        padding: EdgeInsets.only(left: hasNativeBack ? 12 : 0, right: 12),
        child: Obx(
          () {
            final showTitle = controller.showTitle.value;
            return AnimatedOpacity(
              opacity: showTitle ? 1 : 0,
              duration: const Duration(milliseconds: 300),
              child: IgnorePointer(
                ignoring: !showTitle,
                child: _buildAuthorPanel(),
              ),
            );
          },
        ),
      ),
      actions: isPortrait || hasNativeActions
          ? null
          : [ratioWidget(), const SizedBox(width: 16)],
    );
  }

  Widget _buildTabBar() {
    return SizedBox(
      height: 40,
      // 横屏右栏较窄，数字大或字体大时放不下，改为可以左右滑动
      child: LayoutBuilder(
        builder: (_, constraints) => DynTabBar(
          padding: .zero,
          isScrollable: !isPortrait,
          minLabelBarWidth: isPortrait ? null : constraints.maxWidth,
          indicatorSize: .tab,
          tabAlignment: .start,
          controller: tabController,
          labelPadding: const .symmetric(horizontal: 12),
          dividerColor: colorScheme.outline.withValues(alpha: 0.1),
          onTap: (value) {
            if (!tabController.indexIsChanging) {
              final positions = PrimaryScrollController.of(context).positions;
              if (positions.length == 1) {
                final postion = positions.single;
                if (postion.pixels >= postion.maxScrollExtent) {
                  postion.jumpTo(postion.pixels);
                }
                switch (value) {
                  case 0:
                    _onRefresh(_repostController.onRefresh());
                  case 1:
                    _onRefresh(controller.onRefresh());
                  case 2:
                    _onRefresh(_likeController.onRefresh());
                }
              } else if (positions.length > 1) {
                positions.elementAt(1).jumpTo(0);
              }
            }
          },
          tabs: DynType.values
              .map(
                (e) => Tab(
                  child: Obx(() {
                    final count = switch (e) {
                      .repost => _repostController.count.value,
                      .reply => controller.count.value,
                      .like => _likeController.count.value,
                    };
                    return Text(
                      '${e.label}${count < 0 ? '' : ' ${NumUtils.numFormat(count)}'}',
                    );
                  }),
                ),
              )
              .toList(),
        ),
      ),
    );
  }

  Widget _buildTabBody([bool isPortrait = true]) {
    Widget reply = CustomScrollView(
      controller: isPortrait ? null : _horizontalReplyScroll,
      primary: isPortrait,
      key: const PageStorageKey(DynType.reply),
      physics: ReloadScrollPhysics(
        controller: controller,
        parent: isPortrait ? platformAlwaysClampingPhysics : null,
      ),
      slivers: [
        buildReplyHeader(isPortrait),
        Obx(() => replyList(controller.loadingState.value)),
      ],
    );
    if (!isPortrait) {
      reply = refreshIndicator(onRefresh: controller.onRefresh, child: reply);
    }

    final child = RailTabBarView(
      controller: tabController,
      hitTestBehavior: .translucent,
      physics: const NeverScrollableScrollPhysics(),
      horizontalDragGestureRecognizer:
          CustomHorizontalDragGestureRecognizer.new,
      children: DynType.values.map((e) {
        final page = switch (e) {
          .repost => DynRepostPage(
            isPortrait: isPortrait,
            id: controller.dynItem.idStr,
            controller: _repostController,
          ),
          .reply => reply,
          .like => DynLikePage(
            isPortrait: isPortrait,
            id: controller.dynItem.idStr,
            controller: _likeController,
          ),
        };
        if (isPortrait) {
          return NotificationListener<ScrollNotification>(
            onNotification: (event) {
              if (event.depth == 0 &&
                  event.metrics.axis == Axis.vertical &&
                  event.context != null) {
                final scrollable = Scrollable.maybeOf(
                  event.context!,
                  axis: Axis.vertical,
                );
                if (scrollable != null) _portraitTabs[e] = scrollable;
              }
              return false;
            },
            child: page,
          );
        }
        return switch (e) {
          .repost => PrimaryScrollController(
            controller: _horizontalRepostScroll,
            child: page,
          ),
          .like => PrimaryScrollController(
            controller: _horizontalLikeScroll,
            child: page,
          ),
          .reply => page,
        };
      }).toList(),
    );
    if (isPortrait) {
      return Stack(
        clipBehavior: .none,
        children: [
          child,
          Positioned(
            left: 0,
            right: 0,
            top: displacement,
            child: RefreshIndicator_(isRefreshing: _isRefreshing),
          ),
        ],
      );
    }
    return child;
  }

  Widget _buildDynPanel() {
    return SliverToBoxWithOffsetAdapter(
      offset: 55,
      onVisibilityChanged: controller.showTitle.call,
      child: Builder(
        builder: (context) {
          _scrollable = Scrollable.maybeOf(context);
          return DynamicPanel(
            item: controller.dynItem,
            isDetail: true,
            isDetailPortraitW: isPortrait,
            onSetPubSetting: controller.onSetPubSetting,
            onEdit: _onEdit,
            onSetReplySubject: controller.onSetReplySubject,
          );
        },
      ),
    );
  }

  List<Widget> _headerSliverBuilder(
    BuildContext context,
    bool innerBoxIsScrolled,
  ) {
    return [
      _buildDynPanel(),
      const SliverPinnedGap(extent: 0),
    ];
  }

  Widget _buildPortrait() {
    return DynLayout(
      left: NotificationListener<ScrollUpdateNotification>(
        onNotification: _onPortraitScroll,
        child: NestedScrollView(
          key: _nestedScrollKey,
          controller: _pageScroll,
          scrollBehavior: const NoOverscrollIndicator(),
          headerSliverBuilder: _headerSliverBuilder,
          body: ScaffoldLayout(
            appBar: _buildTabBar(),
            body: _buildTabBody(),
          ),
        ),
      ),
    );
  }

  Widget _buildHorizontal() {
    final overlayHeader = RailViewportScope.of(context)?.normalizedTop ?? false;
    return DynLayout(
      horizontalPadding: !overlayHeader,
      left: CustomScrollView(
        controller: _pageScroll,
        primary: false,
        slivers: [
          ViewSliverSafeArea.bottom(
            sliver: _buildDynPanel(),
          ),
        ],
      ),
      right: MiniScaffold(
        body: ScaffoldLayout(
          appBar: _buildTabBar(),
          body: _buildTabBody(false),
        ),
      ),
      ratio: controller.ratio,
    );
  }

  /// iPhone Duo：发评论放进了竖状态栏，页面上的悬浮按钮这时不显示
  Widget _unlessInRail(Widget child) => ValueListenableBuilder(
    valueListenable: IOSNativeTabBar.pageActionsVisible,
    builder: (context, inRail, child) =>
        inRail ? const SizedBox.shrink() : child!,
    child: child,
  );

  Widget _buildBottom() {
    // 设置里关掉了动态操作栏时只显示发评论按钮；竖状态栏里的按钮也按这个
    // 设置决定，两边一致
    if (!controller.showDynActionBar) {
      return _unlessInRail(fabButton);
    }

    final primary = colorScheme.primary;
    final outline = colorScheme.outline;
    final btnStyle = ButtonStyle(
      tapTargetSize: .padded,
      overlayColor: overlayColor(outline),
      foregroundColor: WidgetStatePropertyAll(outline),
      padding: const WidgetStatePropertyAll(.symmetric(horizontal: 15)),
    );

    Widget textIconButton({
      required IconData icon,
      required String text,
      required DynamicStat? stat,
      required ValueChanged<Color> onPressed,
      IconData? activatedIcon,
    }) {
      final bool status;
      final String count;
      if (stat != null) {
        status = stat.status ?? false;
        count = stat.count != null ? NumUtils.numFormat(stat.count) : text;
      } else {
        status = false;
        count = text;
      }
      final color = status ? primary : outline;
      final child = Icon(status ? activatedIcon : icon, size: 16, color: color);
      return TextButton.icon(
        icon: child,
        style: btnStyle,
        onPressed: () => onPressed(child.color!),
        label: Text(count, style: TextStyle(color: color)),
      );
    }

    return Builder(
      builder: (context) {
        final padding = MediaQuery.viewPaddingOf(context);
        return Padding(
          padding: .only(left: padding.left, right: padding.right),
          child: Column(
            mainAxisSize: .min,
            crossAxisAlignment: .end,
            children: [
              // 发评论在竖状态栏里时不显示
              _unlessInRail(
                Padding(
                  padding: const .only(
                    right: kFloatingActionButtonMargin,
                    bottom: kFloatingActionButtonMargin,
                  ),
                  child: replyButton,
                ),
              ),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  border: Border(
                    top: BorderSide(
                      color: colorScheme.outline.withValues(alpha: 0.08),
                    ),
                  ),
                ),
                child: Padding(
                  padding: .only(bottom: padding.bottom),
                  // 竖状态栏里点了转发或点赞，这里也要更新
                  child: ValueListenableBuilder(
                    valueListenable: _statVersion,
                    builder: (context, _, _) {
                      final moduleStat = controller.dynItem.modules.moduleStat;
                      return Row(
                        children: [
                          Expanded(
                            child: textIconButton(
                              icon: FontAwesomeIcons.shareFromSquare,
                              text: '转发',
                              stat: moduleStat?.forward,
                              onPressed: (_) => _repost(),
                            ),
                          ),
                          Expanded(
                            child: textIconButton(
                              icon: CustomIcons.share_node,
                              text: '分享',
                              stat: null,
                              onPressed: (_) => _share(),
                            ),
                          ),
                          Expanded(
                            child: textIconButton(
                              icon: FontAwesomeIcons.comment,
                              text: '评论',
                              stat: moduleStat?.comment,
                              onPressed: _jumpToComment,
                            ),
                          ),
                          Expanded(
                            child: textIconButton(
                              icon: FontAwesomeIcons.thumbsUp,
                              activatedIcon: FontAwesomeIcons.solidThumbsUp,
                              text: '点赞',
                              stat: moduleStat?.like,
                              onPressed: (_) => _like(),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget buildReplyHeader([bool isPortrait = true]) {
    final secondary = colorScheme.secondary;
    final child = Padding(
      padding: const .fromLTRB(12, 2.5, 6, 2.5),
      child: Obx(
        () {
          final sortType = controller.sortType.value;
          return Row(
            mainAxisAlignment: .spaceBetween,
            children: [
              Text(sortType.desc),
              TextButton.icon(
                style: Style.buttonStyle.copyWith(
                  overlayColor: overlayColor(secondary),
                  foregroundColor: WidgetStatePropertyAll(secondary),
                ),
                onPressed: controller.queryBySort,
                icon: Icon(Icons.sort, size: 16, color: secondary),
                label: Text(
                  sortType.descShort,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          );
        },
      ),
    );
    return SliverFloatingHeaderWidget(
      backgroundColor: colorScheme.surface,
      child: child,
    );
  }

  void _jumpToComment([_]) {
    if (!isPortrait) return;
    try {
      final position = PrimaryScrollController.of(context).position;
      position.jumpTo(position.maxScrollExtent);
    } catch (_) {}
  }
}
