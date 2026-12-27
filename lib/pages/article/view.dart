import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/appbar/rail_floating_app_bar.dart';
import 'package:PiliPlus/common/widgets/native_comment_button.dart';
import 'package:PiliPlus/common/assets.dart';
import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/badge.dart';
import 'package:PiliPlus/common/widgets/button/style.dart';
import 'package:PiliPlus/common/widgets/flutter/refresh_indicator.dart';
import 'package:PiliPlus/common/widgets/gesture/horizontal_drag_gesture_recognizer.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/image/opus_gallery_layout.dart';
import 'package:PiliPlus/common/widgets/image_viewer/hero.dart';
import 'package:PiliPlus/common/widgets/loading_widget/http_error.dart';
import 'package:PiliPlus/common/widgets/rail_page_view.dart';
import 'package:PiliPlus/common/widgets/scaffold/mini_scaffold.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart'
    show tabBarScrollPhysics;
import 'package:PiliPlus/common/widgets/sliver/sliver_reverse.dart';
import 'package:PiliPlus/common/widgets/sliver/sliver_to_box_adapter.dart';
import 'package:PiliPlus/common/widgets/view_safe_area.dart';
import 'package:PiliPlus/common/widgets/view_sliver_safe_area.dart';
import 'package:PiliPlus/models/common/dynamic/article_type.dart';
import 'package:PiliPlus/models/common/image_preview_type.dart';
import 'package:PiliPlus/models/dynamics/article_content_model.dart' show Pic;
import 'package:PiliPlus/models/dynamics/result.dart' show DynamicStat, Tribee;
import 'package:PiliPlus/pages/article/controller.dart';
import 'package:PiliPlus/pages/article/widgets/article_ops.dart';
import 'package:PiliPlus/pages/article/widgets/html_render.dart';
import 'package:PiliPlus/pages/article/widgets/opus_content.dart';
import 'package:PiliPlus/pages/article/widgets/sliver_to_box_adapter.dart';
import 'package:PiliPlus/pages/common/dyn/common_dyn_page.dart';
import 'package:PiliPlus/pages/common/dyn/dyn_layout.dart';
import 'package:PiliPlus/pages/common/dyn/reply_storage_mixin.dart';
import 'package:PiliPlus/pages/dynamics_repost/view.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/date_utils.dart';
import 'package:PiliPlus/utils/extension/context_ext.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/extension/num_ext.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/grid.dart';
import 'package:PiliPlus/utils/image_utils.dart';
import 'package:PiliPlus/utils/ios/native_page_actions.dart';
import 'package:PiliPlus/utils/ios/native_tab_bar.dart';
import 'package:PiliPlus/utils/num_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:PiliPlus/utils/reply_scheme_helper.dart';
import 'package:PiliPlus/utils/share_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:cached_network_image_ce/cached_network_image.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:html/parser.dart' as parser;
import 'package:material_ui/material_ui.dart';

class ArticlePage extends StatefulWidget {
  const ArticlePage({super.key});

  static Future<void>? toArticlePage({
    required String id,
    required ArticleType type,
    int? rootRpId,
    int? secondRpId,
    bool viewComment = false,
    bool off = false,
  }) {
    return Get.offOrToNamed(
      '/articlePage',
      arguments: {
        'id': id,
        'type': type,
        rootRpIdKey: ?rootRpId,
        secondRpIdKey: ?secondRpId,
        if (viewComment) 'viewComment': true,
      },
      off: off,
      preventDuplicates: false,
    );
  }

  @override
  State<ArticlePage> createState() => _ArticlePageState();
}

class _ArticlePageState extends CommonDynPageState<ArticlePage>
    with DynReplyLocateStateMixin, ReplyStorageMixin {
  @override
  late final ArticleController controller;
  @override
  bool get isArticle => true;

  @override
  dynamic get arguments => {'id': controller.id};

  /// 不为空时，竖屏的列表以评论为中心，打开就停在评论；正文在它上面，要倒序
  /// 排列。横屏时评论在右栏，正文照常从头排
  UniqueKey? _centerKey;
  bool get reverse => isPortrait && _centerKey != null;

  ModalRoute<dynamic>? _nativeRoute;
  final _horizontalReplyScroll = ScrollController();
  final List<Worker> _nativeWorkers = [];
  bool _nativeUpdateScheduled = false;
  bool _publishedScrollToTop = false;

  Iterable<ScrollPosition> get _visibleScrollPositions sync* {
    final primary = PrimaryScrollController.maybeOf(context);
    if (primary != null) {
      yield* primary.positions;
    }
    if (!isPortrait) {
      yield* _horizontalReplyScroll.positions;
    }
  }

  bool get _canScrollToTop => _visibleScrollPositions.any(
    (position) =>
        position.hasContentDimensions &&
        position.pixels - position.minScrollExtent > 40,
  );

  @override
  void initState() {
    final args = Get.arguments;
    controller = Get.putOrFind(
      ArticleController.new,
      tag: (args['type']! as ArticleType).name + args['id']!,
    );
    if (args.containsKey('viewComment') || controller.rootRpId != null) {
      _centerKey = UniqueKey();
    }
    super.initState();
    _nativeWorkers.addAll([
      ever(controller.isLoaded, (_) => _scheduleNativeActions()),
      ever(controller.stats, (_) => _scheduleNativeActions()),
      ever(controller.count, (_) => _scheduleNativeActions()),
    ]);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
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
    for (final worker in _nativeWorkers) {
      worker.dispose();
    }
    _horizontalReplyScroll.dispose();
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

  String? _countLabel(int? value) =>
      value == null || value < 0 ? null : NumUtils.compactCount(value);

  bool get _canShareToMsg =>
      controller.isLoaded.value &&
      controller.commentType == 12 &&
      controller.stats.value != null &&
      controller.opusData?.modules.moduleBlocked == null;

  void _publishNativeActions() {
    final route = _nativeRoute;
    if (route == null) return;
    final stats = controller.stats.value;
    final loaded = controller.isLoaded.value;
    final moreMenu = <NativePageMenuItem>[
      NativePageMenuItem(
        id: 'more:openInBrowser',
        title: '浏览器打开',
        symbol: 'safari',
        enabled: loaded,
      ),
      NativePageMenuItem(
        id: 'more:share',
        title: '分享',
        symbol: 'square.and.arrow.up',
        enabled: loaded,
      ),
      NativePageMenuItem(
        id: 'more:copyLink',
        title: '复制链接',
        symbol: 'doc.on.doc',
        enabled: loaded,
      ),
      if (_canShareToMsg)
        const NativePageMenuItem(
          id: 'more:shareMsg',
          title: '分享至消息',
          symbol: 'paperplane',
        ),
    ];
    _publishedScrollToTop = _canScrollToTop;
    IOSNativeTabBar.setPageActions(
      route: route,
      actions: [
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
        if (stats != null) ...[
          NativePageAction(
            id: 'like',
            title: '点赞',
            count: _countLabel(stats.like?.count),
            selected: stats.like?.status ?? false,
            selectedColor: colorScheme.primary.toARGB32(),
          ),
          NativePageAction(
            id: 'favorite',
            title: '收藏',
            symbol: (stats.favorite?.status ?? false) ? 'star.fill' : 'star',
            count: _countLabel(stats.favorite?.count),
            selected: stats.favorite?.status ?? false,
            selectedColor: colorScheme.primary.toARGB32(),
          ),
          NativePageAction(
            id: 'comment',
            title: '查看评论',
            count: _countLabel(
              controller.count.value >= 0
                  ? controller.count.value
                  : stats.comment?.count,
            ),
          ),
          NativePageAction(
            id: 'repost',
            title: '转发',
            count: _countLabel(stats.forward?.count),
          ),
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
    final positions = _visibleScrollPositions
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
      case 'more:openInBrowser':
        if (controller.isLoaded.value) PageUtils.inAppWebview(controller.url);
      case 'more:share':
        if (controller.isLoaded.value) ShareUtils.shareText(controller.url);
      case 'more:copyLink':
        if (controller.isLoaded.value) Utils.copyText(controller.url);
      case 'more:shareMsg':
        await _onShareMsg();
      case 'splitRatio':
        showRatioDialog();
      case 'scrollToTop':
        await _scrollToTop();
      case 'like':
        await controller.onLike();
      case 'favorite':
        await controller.onFav();
      case 'comment':
        _jumpToComment();
      case 'repost':
        _onRepost(null, controller.stats.value?.forward);
    }
    if (mounted) _scheduleNativeActions();
  }

  @override
  bool onNotification(UserScrollNotification notification) {
    // 横屏时读过左栏的正文，转回竖屏就停在正文的位置，不再跳到评论
    if (!isPortrait &&
        _centerKey != null &&
        notification.metrics.axis == .vertical &&
        notification.context?.findAncestorWidgetOfExactType<SelectionArea>() !=
            null) {
      _centerKey = null;
    }
    return super.onNotification(notification);
  }

  @override
  Widget build(BuildContext context) {
    _scheduleNativeActions();
    final isInnerPortrait = IOSNativeTabBar.isInnerPortraitMode(context);
    final overlayHeader =
        (RailViewportScope.of(context)?.normalizedTop ?? false) ||
        isInnerPortrait;
    return NotificationListener<ScrollNotification>(
      onNotification: _onPageScroll,
      child: fabAnimWrapper(
        child: SimpleScaffold(
          overlayAppBar: overlayHeader,
          appBar: Obx(
            () => RailFloatingAppBar(
              overlay: overlayHeader,
              visible: controller.isLoaded.value && controller.showTitle.value,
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
              child: _buildPage(),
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

  Widget _buildPage() {
    if (isPortrait) {
      return DynLayout(
        left: SelectionArea(
          child: CustomScrollView(
            primary: true,
            key: _centerKey,
            center: _centerKey,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              _buildContent(),
              SelectionContainer.disabled(
                child: SliverToBoxAdapter(
                  child: Divider(
                    thickness: 8,
                    color: colorScheme.outline.withValues(alpha: 0.05),
                  ),
                ),
              ),
              SelectionContainer.disabled(
                key: _centerKey,
                child: buildReplyHeader(),
              ),
              SelectionContainer.disabled(
                child: Obx(() => replyList(controller.loadingState.value)),
              ),
            ],
          ),
        ),
      );
    }

    final hasVerticalRail =
        RailViewportScope.of(context)?.normalizedTop ?? false;
    return DynLayout(
      horizontalPadding: !hasVerticalRail,
      left: SelectionArea(
        child: CustomScrollView(
          primary: true,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            ViewSliverSafeArea.bottom(
              sliver: _buildContent(),
            ),
          ],
        ),
      ),
      right: MiniScaffold(
        body: refreshIndicator(
          onRefresh: controller.onRefresh,
          child: CustomScrollView(
            key: replyStorageKey,
            controller: _horizontalReplyScroll,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              buildReplyHeader(),
              Obx(() => replyList(controller.loadingState.value)),
            ],
          ),
        ),
      ),
      ratio: controller.ratio,
    );
  }

  Widget _buildContent() => SliverPadding(
    padding: const .symmetric(horizontal: 12, vertical: 8),
    sliver: Obx(
      () {
        if (controller.isLoaded.value) {
          final Widget content;
          late final modules = controller.opusData?.modules;
          if (controller.opus != null) {
            // if (kDebugMode) debugPrint('json page');
            content = OpusContent(
              opus: controller.opus!,
              images: controller.images,
              opusId: controller.id,
              reverse: reverse,
            );
          } else if (modules?.moduleBlocked case final moduleBlocked?) {
            // if (kDebugMode) debugPrint('moduleBlocked');
            content = SliverToBoxAdapter(
              child: moduleBlockedItem(context, colorScheme, moduleBlocked),
            );
          } else if (controller.articleData?.content != null) {
            if (controller.articleData?.type == 3) {
              // json
              return ArticleOpus(
                reverse: reverse,
                ops: controller.articleData?.ops,
              );
            }
            // if (kDebugMode) debugPrint('html page');
            final res = parser.parse(controller.articleData!.content!);
            if (res.body!.children.isEmpty) {
              content = SliverToBoxAdapter(
                child: htmlRender(
                  context: context,
                  html: controller.articleData!.content!,
                ),
              );
            } else {
              content = SliverListReverse.separated(
                reverse: reverse,
                itemCount: res.body!.children.length,
                itemBuilder: (context, index) {
                  return htmlRender(
                    context: context,
                    element: res.body!.children[index],
                  );
                },
                separatorBuilder: (_, _) => const SizedBox(height: 10),
              );
            }
          } else {
            content = const SliverToBoxAdapter(child: Text('NULL'));
          }

          final isOpus = controller.type == .opus;

          return SliverMainAxisGroup(
            slivers: [
              if (isOpus)
                if (modules?.moduleTop?.display?.album?.pics case final pics?
                    when pics.isNotEmpty)
                  SliverToBoxAdapter(child: _buildImageGallery(pics)),
              if (controller.summary.title != null)
                SliverToBoxWithVisibilityAdapter(
                  onVisibilityChanged: controller.showTitle.call,
                  child: Text(
                    controller.summary.title!,
                    style: const TextStyle(fontSize: 17, fontWeight: .bold),
                  ),
                ),
              SliverToBoxAdapter(child: _buildAuthor()),
              if (isOpus) ...?modules?.moduleTribee?.items?.map(_buildTribee),
              if (isOpus && modules?.moduleCollection != null)
                SliverToBoxAdapter(
                  child: SelectionContainer.disabled(
                    child: opusCollection(
                      colorScheme,
                      modules!.moduleCollection!,
                    ),
                  ),
                ),
              content,
            ],
          );
        }

        return const SliverToBoxAdapter();
      },
    ),
  );

  Widget _buildTribee(Tribee tribee) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const .only(bottom: 8),
        child: Material(
          borderRadius: Style.borderRadius6,
          color: colorScheme.onInverseSurface,
          child: InkWell(
            borderRadius: Style.borderRadius6,
            onTap: tribee.jumpUrl == null
                ? null
                : () => PiliScheme.routePushFromUrl(tribee.jumpUrl!),
            child: Padding(
              padding: const .symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  NetworkImgLayer(
                    src: tribee.faceUrl,
                    width: 30,
                    height: 30,
                    borderRadius: Style.borderRadius6,
                  ),
                  const SizedBox(width: 10),
                  Text('${tribee.name}${tribee.suffix ?? ''}'),
                  SizedBox(
                    height: 20,
                    child: VerticalDivider(
                      width: 20,
                      color: colorScheme.outline.withValues(alpha: .4),
                    ),
                  ),
                  Text(
                    '${tribee.dynCountText ?? ''} · ${tribee.latestTimeText ?? ''}',
                    style: TextStyle(
                      fontSize: 13,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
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
                  child: Obx(() {
                    if (controller.isLoaded.value &&
                        controller.showTitle.value) {
                      return Text(
                        controller.summary.title ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      );
                    }
                    return const SizedBox.shrink();
                  }),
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
      final title = Padding(
        padding: EdgeInsets.only(
          left: horizontalPad.left,
          right: horizontalPad.right,
          top: topInset + 12,
          bottom: 10,
        ),
        child: Obx(() {
          if (controller.isLoaded.value && controller.showTitle.value) {
            return Text(
              controller.summary.title ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            );
          }
          return const SizedBox.shrink();
        }),
      );
      return PreferredSize(
        preferredSize: Size.fromHeight(topInset + 48),
        child: ViewSafeArea.horizontal(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxWidth = constraints.maxWidth;
              final double pad;
              final double colWidth;
              if (isPortrait) {
                pad = math.max(maxWidth / 2 - Grid.smallCardWidth, 0.0);
                colWidth = maxWidth - 2 * pad;
              } else {
                pad = 0.0;
                colWidth = maxWidth * controller.ratio;
              }
              final headerBar = Material(
                color: colorScheme.surface,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Padding(
                    padding: EdgeInsets.only(left: pad),
                    child: SizedBox(width: colWidth, child: title),
                  ),
                ),
              );
              if (isPortrait) {
                return headerBar;
              }
              return Align(
                alignment: Alignment.topLeft,
                child: SizedBox(width: pad + colWidth, child: headerBar),
              );
            },
          ),
        ),
      );
    }
    return AppBar(
      automaticallyImplyLeading: !hasNativeBack,
      title: Obx(() {
        if (controller.isLoaded.value && controller.showTitle.value) {
          return Text(controller.summary.title!);
        }
        return const SizedBox.shrink();
      }),
      actions: hasNativeActions
          ? null
          : [
              const SizedBox(width: 4),
              if (!isPortrait) ratioWidget(),
              IconButton(
                tooltip: '浏览器打开',
                onPressed: () => PageUtils.inAppWebview(controller.url),
                icon: const Icon(Icons.open_in_browser_outlined, size: 19),
              ),
              PopupMenuButton(
                icon: const Icon(Icons.more_vert, size: 19),
                itemBuilder: (BuildContext context) => <PopupMenuEntry>[
                  PopupMenuItem(
                    onTap: () => ShareUtils.shareText(controller.url),
                    child: const Row(
                      spacing: 10,
                      mainAxisSize: .min,
                      children: [
                        Icon(Icons.share_outlined, size: 19),
                        Text('分享'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    onTap: () => Utils.copyText(controller.url),
                    child: const Row(
                      spacing: 10,
                      mainAxisSize: .min,
                      children: [
                        Icon(Icons.copy_rounded, size: 19),
                        Text('复制链接'),
                      ],
                    ),
                  ),
                  if (_canShareToMsg)
                    PopupMenuItem(
                      onTap: _onShareMsg,
                      child: const Row(
                        spacing: 10,
                        mainAxisSize: .min,
                        children: [
                          Icon(Icons.forward_to_inbox, size: 19),
                          Text('分享至消息'),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 6),
            ],
    );
  }

  Future<void> _onShareMsg() async {
    final summary = controller.summary;
    try {
      if (summary.cover == null) {
        if (!await controller.getArticleInfo(true)) {
          return;
        }
      }
      if (mounted) {
        PageUtils.pmShare(
          context,
          content: {
            "id": controller.commentId,
            "title": "- 哔哩哔哩专栏",
            "headline": summary.title!, // throw
            "source": 6,
            "thumb": summary.cover!,
            "author": summary.author!.name,
            "author_id": summary.author!.mid.toString(),
          },
        );
      }
    } catch (e) {
      SmartDialog.showToast(e.toString());
    }
  }

  Widget _buildBottom() {
    if (!controller.showDynActionBar) {
      return fabButton;
    }

    late final primary = colorScheme.primary;
    late final outline = colorScheme.outline;
    late final btnStyle = ButtonStyle(
      tapTargetSize: .padded,
      overlayColor: overlayColor(outline),
      foregroundColor: WidgetStatePropertyAll(outline),
      padding: const WidgetStatePropertyAll(.symmetric(horizontal: 15)),
    );

    return Builder(
      builder: (context) {
        final padding = MediaQuery.viewPaddingOf(context);
        return Padding(
          padding: .only(left: padding.left, right: padding.right),
          child: Obx(() {
            final stats = controller.stats.value;

            final fab = Padding(
              padding: .only(
                right: kFloatingActionButtonMargin,
                bottom:
                    kFloatingActionButtonMargin +
                    (stats != null ? 0 : padding.bottom),
              ),
              child: replyButton,
            );

            if (stats == null) {
              return Align(alignment: .bottomRight, child: fab);
            }

            Widget textIconButton({
              required IconData icon,
              required String text,
              required DynamicStat? stat,
              required VoidCallback onPressed,
              IconData? activatedIcon,
            }) {
              final bool status;
              final String count;
              if (stat != null) {
                status = stat.status ?? false;
                count = stat.count != null
                    ? NumUtils.numFormat(stat.count)
                    : text;
              } else {
                status = false;
                count = text;
              }
              final color = status ? primary : outline;
              return TextButton.icon(
                style: btnStyle,
                onPressed: onPressed,
                label: Text(count, style: TextStyle(color: color)),
                icon: Icon(
                  status ? activatedIcon : icon,
                  size: 16,
                  color: color,
                ),
              );
            }

            return Column(
              mainAxisSize: .min,
              crossAxisAlignment: .end,
              children: [
                fab,
                Container(
                  decoration: BoxDecoration(
                    color: colorScheme.surface,
                    border: Border(
                      top: BorderSide(
                        color: colorScheme.outline.withValues(alpha: 0.08),
                      ),
                    ),
                  ),
                  padding: .only(bottom: padding.bottom),
                  child: Row(
                    children: [
                      Expanded(
                        child: Builder(
                          builder: (btnContext) {
                            final forward = stats.forward;
                            return textIconButton(
                              text: '转发',
                              icon: FontAwesomeIcons.shareFromSquare,
                              stat: forward,
                              onPressed: () => _onRepost(btnContext, forward),
                            );
                          },
                        ),
                      ),
                      // Expanded(
                      //   child: textIconButton(
                      //     text: '分享',
                      //     icon: CustomIcons.share_node,
                      //     stat: null,
                      //     onPressed: () => ShareUtils.shareText(controller.url),
                      //   ),
                      // ),
                      Expanded(
                        child: textIconButton(
                          icon: FontAwesomeIcons.star,
                          activatedIcon: FontAwesomeIcons.solidStar,
                          text: '收藏',
                          stat: stats.favorite,
                          onPressed: controller.onFav,
                        ),
                      ),
                      Expanded(
                        child: textIconButton(
                          icon: FontAwesomeIcons.comment,
                          text: '评论',
                          stat: stats.comment,
                          onPressed: _jumpToComment,
                        ),
                      ),
                      Expanded(
                        child: textIconButton(
                          icon: FontAwesomeIcons.thumbsUp,
                          activatedIcon: FontAwesomeIcons.solidThumbsUp,
                          text: '点赞',
                          stat: stats.like,
                          onPressed: controller.onLike,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          }),
        );
      },
    );
  }

  void _onRepost(BuildContext? btnContext, DynamicStat? forward) {
    if (controller.opusData == null &&
        controller.articleData?.dynIdStr == null) {
      SmartDialog.showToast('err: ${controller.id}');
      return;
    }
    final summary = controller.summary;
    showModalBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => RepostPanel(
        item: controller.opusData,
        dynIdStr: controller.articleData?.dynIdStr,
        pic: summary.cover,
        title: summary.title,
        uname: summary.author?.name,
        replyInfo: (
          oid: controller.oid,
          replyType: controller.replyType,
        ),
        mentionItem: summary.author?.mentionItem,
        onSuccess: forward == null
            ? null
            : () {
                forward.count += 1;
                btnContext?.refresh();
                controller.stats.refresh();
                _scheduleNativeActions();
              },
      ),
    );
  }

  Widget _buildImageGallery(List<Pic> pics) {
    final length = pics.length;
    Widget child = Stack(
      clipBehavior: .none,
      children: [
        RailPageView.builder(
          physics: tabBarScrollPhysics,
          horizontalDragGestureRecognizer:
              CustomHorizontalDragGestureRecognizer.new,
          onPageChanged: controller.topIndex.call,
          itemCount: length,
          itemBuilder: (context, index) {
            final pic = pics[index];
            Widget child = CachedNetworkImage(
              width: .infinity,
              gaplessPlayback: true,
              fit: pic.isLongPic == true ? .cover : null,
              imageUrl: ImageUtils.thumbnailUrl(pic.url, quality: 60),
              fadeInDuration: const Duration(milliseconds: 120),
              fadeOutDuration: const Duration(milliseconds: 120),
              placeholder: (_, _) => Image.asset(Assets.loading),
            );
            if (!(pic.isLongPic ?? false) &&
                pic.width != null &&
                pic.height != null) {
              child = AspectRatio(
                aspectRatio: pic.width! / pic.height!,
                child: child,
              );
            }
            return GestureDetector(
              behavior: .opaque,
              onTap: () => PageUtils.imageView(
                quality: 60,
                imgList: pics.map((e) => SourceModel(url: e.url!)).toList(),
                initialPage: index,
              ),
              child: fromHero(
                tag: pic.url!,
                child: Stack(
                  clipBehavior: .none,
                  alignment: .center,
                  children: [
                    child,
                    if (pic.isLongPic == true)
                      const PBadge(
                        right: 12,
                        bottom: 12,
                        text: '长图',
                        type: .primary,
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        Obx(
          () => PBadge(
            top: 6,
            right: 6,
            type: .gray,
            text: '${controller.topIndex.value + 1}/$length',
          ),
        ),
      ],
    );
    late final pic = pics.first;
    if (pics.length == 1 && pic.width != null && pic.height != null) {
      child = OpusGalleryLayout(
        width: pic.width!,
        height: pic.height!,
        child: child,
      );
    } else {
      child = AspectRatio(
        aspectRatio: Style.aspectRatio16x9,
        child: child,
      );
    }
    return Padding(
      padding: const .only(bottom: 10),
      child: child,
    );
  }

  Widget? _buildAuthor() {
    final pubTime =
        controller.opusData?.modules.moduleAuthor?.pubTs ??
        controller.articleData?.publishTime;
    return Padding(
      padding: const .symmetric(vertical: 10),
      child: GestureDetector(
        onTap: () => Get.toNamed(
          '/member?mid=${controller.summary.author?.mid}',
        ),
        child: SelectionContainer.disabled(
          child: Row(
            spacing: 10,
            children: [
              NetworkImgLayer(
                width: 40,
                height: 40,
                type: .avatar,
                src: controller.summary.author?.face,
              ),
              Flexible(
                child: Column(
                  crossAxisAlignment: .start,
                  children: [
                    Text(controller.summary.author?.name ?? ''),
                    if (pubTime != null)
                      Text(
                        DateFormatUtils.format(pubTime),
                        style: TextStyle(
                          fontSize: 11,
                          color: colorScheme.outline,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _jumpToComment() {
    if (!isPortrait) return;
    if (_centerKey == null) {
      _centerKey = UniqueKey();
      setState(() {});
    } else {
      PrimaryScrollController.of(context).jumpToTop();
    }
  }

  @override
  Widget httpError({String? errMsg, VoidCallback? onReload}) {
    return ArticleSliverToBoxAdapter(
      child: HttpError(
        isSliver: false,
        errMsg: errMsg,
        onReload: controller.onReload,
      ),
    );
  }
}
