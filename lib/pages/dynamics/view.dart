import 'dart:math' show max;

import 'package:PiliPlus/common/widgets/home_tools_slot.dart';
import 'package:PiliPlus/common/widgets/rail_page_view.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart' show tabBarView;
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/common/dynamic/up_panel_position.dart';
import 'package:PiliPlus/models/dynamics/up.dart';
import 'package:PiliPlus/pages/common/common_page.dart';
import 'package:PiliPlus/pages/dynamics/controller.dart';
import 'package:PiliPlus/pages/dynamics/widgets/up_panel.dart';
import 'package:PiliPlus/pages/dynamics_create/view.dart';
import 'package:PiliPlus/pages/dynamics_tab/view.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/feed_back.dart';
import 'package:PiliPlus/utils/ios/native_tab_bar.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart' hide DraggableScrollableSheet;

class DynamicsPage extends StatefulWidget {
  const DynamicsPage({super.key});

  @override
  State<DynamicsPage> createState() => _DynamicsPageState();
}

class _DynamicsPageState extends CommonPageState<DynamicsPage>
    with AutomaticKeepAliveClientMixin {
  static const _upPanelWidth = 64.0;
  final _dynamicsController = Get.putOrFind(DynamicsController.new);
  UpPanelPosition get upPanelPosition => _dynamicsController.upPanelPosition;
  late final MainController _mainController = Get.find<MainController>();

  @override
  bool get wantKeepAlive => true;

  late final NativeTopTabSync _topTabSync;
  final ValueNotifier<double> _feedPixels = ValueNotifier<double>(0.0);

  void _syncActiveFeedPixels() {
    if (!mounted) return;
    final sc = _dynamicsController.controller?.scrollController;
    final next = (sc != null && sc.hasClients) ? sc.position.pixels : 0.0;
    if ((next - _feedPixels.value).abs() > 0.01) {
      _feedPixels.value = next;
    }
  }

  void _onDynamicsTabChanged() {
    _syncActiveFeedPixels();
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncActiveFeedPixels());
  }

  @override
  void initState() {
    super.initState();
    _topTabSync = NativeTopTabSync(
      group: 'dynamics',
      controller: _dynamicsController.tabController,
    );
    _dynamicsController.tabController.addListener(_onDynamicsTabChanged);
    IOSNativeTabBar.registerTopTabHandler(
      'dynamics',
      owner: this,
      onSelect: (index) {
        if (!mounted || index < 0 || index >= DynamicsTabType.values.length) {
          return;
        }
        feedBack();
        _dynamicsController.tabController.animateTo(index);
      },
      onReselect: (_) {
        if (!mounted) return;
        feedBack();
        IOSNativeTabBar.setTopTabBarCollapseProgress(0, animated: true);
        _dynamicsController.animateToTop();
      },
    );
  }

  @override
  void dispose() {
    _dynamicsController.tabController.removeListener(_onDynamicsTabChanged);
    _feedPixels.dispose();
    _topTabSync.dispose();
    IOSNativeTabBar.unregisterTopTabHandler('dynamics', owner: this);
    super.dispose();
  }

  Widget _createDynamicBtn(ColorScheme colorScheme, {bool isRight = true}) =>
      ValueListenableBuilder<bool>(
        valueListenable: IOSNativeTabBar.homeToolsAvailable,
        builder: (context, available, child) =>
            available && (RailViewportScope.of(context)?.normalizedTop ?? false)
            ? const SizedBox.shrink()
            : child!,
        child: Container(
          width: 34,
          height: 34,
          margin: isRight ? const .only(right: 16) : const .only(left: 16),
          child: IconButton(
            tooltip: '发布动态',
            style: ButtonStyle(
              padding: const WidgetStatePropertyAll(EdgeInsets.zero),
              backgroundColor: WidgetStatePropertyAll(
                colorScheme.secondaryContainer,
              ),
            ),
            onPressed: () => CreateDynPanel.onCreateDyn(context),
            icon: Icon(
              Icons.add,
              size: 18,
              color: colorScheme.onSecondaryContainer,
            ),
          ),
        ),
      );

  Widget upPanelPart(ColorScheme colorScheme) {
    final isTop = upPanelPosition == .top;
    final needBg = upPanelPosition.index > 2;
    return Material(
      type: needBg ? .canvas : .transparency,
      color: needBg ? colorScheme.surface : null,
      child: SizedBox(
        width: isTop ? null : _upPanelWidth,
        height: isTop ? 76 : null,
        child: NotificationListener<ScrollEndNotification>(
          onNotification: (notification) {
            final metrics = notification.metrics;
            if (metrics.pixels >= metrics.maxScrollExtent - 300) {
              _dynamicsController.onLoadMore();
            }
            return false;
          },
          child: Obx(
            () => _buildUpPanel(_dynamicsController.loadingState.value),
          ),
        ),
      ),
    );
  }

  Widget _buildUpPanel(LoadingState<FollowUpModel> upState) {
    return switch (upState) {
      Loading() => const SizedBox.shrink(),
      Success(:final response) => UpPanel(
        upData: response,
        dynamicsController: _dynamicsController,
        feedPixelsListenable: _feedPixels,
      ),
      Error() => Center(
        child: IconButton(
          icon: const Icon(Icons.refresh),
          onPressed: _dynamicsController.onReload,
        ),
      ),
    };
  }

  bool get checkPage =>
      _mainController.homeToolsPlacement.value ==
          HomeToolsPlacement.rightRail ||
      (_mainController.navigationBars[0] != .dynamics &&
          _mainController.selectedIndex.value == 0);

  @override
  bool onNotificationType1(UserScrollNotification notification) {
    if (checkPage) {
      return false;
    }
    return super.onNotificationType1(notification);
  }

  @override
  bool onNotificationType2(ScrollNotification notification) {
    if (checkPage) {
      return false;
    }
    return super.onNotificationType2(notification);
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final colorScheme = ColorScheme.of(context);

    Widget? drawer;
    Widget? endDrawer;

    Widget? leading;
    Widget actions;

    Widget child = tabBarView(
      controller: _dynamicsController.tabController,
      leadingPanelWidth: upPanelPosition == .leftFixed ? _upPanelWidth : 0,
      trailingPanelWidth: upPanelPosition == .rightFixed ? _upPanelWidth : 0,
      children: DynamicsTabType.values
          .map((e) => DynamicsTabPage(dynamicsType: e))
          .toList(),
    );

    final usesNativeGlassTopBar = IOSNativeTabBar.usesNativeTopTabBar(context);
    final topInset = usesNativeGlassTopBar
        ? IOSNativeTabBar.nativeTopTabBarClearance(context)
        : 0.0;

    if (usesNativeGlassTopBar) {
      child = NativeTopTabBarScrollListener(enabled: true, child: child);
    }

    if (upPanelPosition == .leftFixed || upPanelPosition == .rightFixed) {
      child = NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.metrics.axis == Axis.vertical &&
              (notification is ScrollUpdateNotification ||
                  notification is ScrollEndNotification)) {
            final sc = _dynamicsController.controller?.scrollController;
            final next = (sc != null && sc.hasClients)
                ? sc.position.pixels
                : notification.metrics.pixels;
            if ((next - _feedPixels.value).abs() > 0.01) {
              _feedPixels.value = next;
            }
          }
          return false;
        },
        child: child,
      );
    }

    switch (upPanelPosition) {
      case .top:
        child = Column(
          children: [
            if (topInset > 0) SizedBox(height: topInset),
            upPanelPart(colorScheme),
            Expanded(child: child),
          ],
        );
        actions = _createDynamicBtn(colorScheme);
      case .leftFixed:
        child = Row(
          children: [
            upPanelPart(colorScheme),
            Expanded(child: child),
          ],
        );
        actions = _createDynamicBtn(colorScheme);
      case .rightFixed:
        child = Row(
          children: [
            Expanded(child: child),
            upPanelPart(colorScheme),
          ],
        );
        actions = _createDynamicBtn(colorScheme);
      case .leftDrawer:
        drawer = upPanelPart(colorScheme);
        actions = _createDynamicBtn(colorScheme);
        leading = const DrawerButton();
      case .rightDrawer:
        endDrawer = upPanelPart(colorScheme);
        leading = _createDynamicBtn(colorScheme, isRight: false);
        actions = const EndDrawerButton();
    }

    if (usesNativeGlassTopBar) {
      Widget body = onBuild(child);
      if (upPanelPosition != .top) {
        body = FloatingTopBarInset(top: topInset, child: body);
      }
      if (upPanelPosition == .leftDrawer || upPanelPosition == .rightDrawer) {
        final topPad = MediaQuery.viewPaddingOf(context).top;
        body = Stack(
          children: [
            body,
            Positioned(
              top: topPad,
              left: upPanelPosition == .leftDrawer ? 4 : null,
              right: upPanelPosition == .rightDrawer ? 4 : null,
              child: upPanelPosition == .leftDrawer
                  ? const DrawerButton()
                  : const EndDrawerButton(),
            ),
          ],
        );
      }
      return Scaffold(
        primary: false,
        resizeToAvoidBottomInset: false,
        backgroundColor: Colors.transparent,
        drawer: drawer,
        endDrawer: endDrawer,
        body: body,
      );
    }

    final tabRow = Row(
      children: [
        ?leading,
        Expanded(
          child: TabBar(
            dividerHeight: 0,
            isScrollable: true,
            tabAlignment: .start,
            dividerColor: Colors.transparent,
            labelColor: colorScheme.primary,
            indicatorColor: colorScheme.primary,
            controller: _dynamicsController.tabController,
            unselectedLabelColor: colorScheme.onSurface,
            labelStyle:
                TabBarTheme.of(context).labelStyle?.copyWith(fontSize: 13) ??
                const TextStyle(fontSize: 13),
            tabs: DynamicsTabType.values
                .map((e) => Tab(text: e.label))
                .toList(),
            onTap: (index) {
              if (!_dynamicsController.tabController.indexIsChanging) {
                _dynamicsController.animateToTop();
              }
            },
          ),
        ),
        actions,
      ],
    );
    // iPhone Duo 展开竖屏：主页面不再给这一页留出顶部安全区，标签栏和按钮放进
    // 状态栏那一行，位置用系统给的（右边让开状态栏）
    return ValueListenableBuilder(
      valueListenable: _mainController.homeTopBar,
      builder: (context, region, _) {
        const barHeight = 50.0;
        final top = region?.topFor(barHeight) ?? 0.0;
        return Scaffold(
          primary: false,
          resizeToAvoidBottomInset: false,
          backgroundColor: Colors.transparent,
          appBar: PreferredSize(
            preferredSize: .fromHeight(
              region == null ? barHeight : max(region.height, top + barHeight),
            ),
            child: Padding(
              padding: EdgeInsets.only(
                top: top,
                left: region?.padding.left ?? 0,
                right: region?.padding.right ?? 0,
              ),
              child: Align(
                alignment: .topCenter,
                child: SizedBox(height: barHeight, child: tabRow),
              ),
            ),
          ),
          drawer: drawer,
          endDrawer: endDrawer,
          body: onBuild(child),
        );
      },
    );
  }
}
