import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/native_root_surface.dart';

import 'package:PiliPlus/utils/ios/native_tab_tools.dart';
import 'package:PiliPlus/common/widgets/rail_page_view.dart';

import 'package:PiliPlus/common/style.dart';
import 'package:PiliPlus/common/widgets/home_tools_slot.dart';
import 'package:PiliPlus/common/widgets/floating_navigation_bar.dart';
import 'package:PiliPlus/common/widgets/flutter/pop_scope.dart';
import 'package:PiliPlus/common/widgets/image/network_img_layer.dart';
import 'package:PiliPlus/common/widgets/main_layout.dart';
import 'package:PiliPlus/common/widgets/route_aware_mixin.dart';
import 'package:PiliPlus/models/common/dynamic/dynamics_type.dart';
import 'package:PiliPlus/models/common/dynamic/up_panel_position.dart';
import 'package:PiliPlus/models/common/nav_bar_config.dart';
import 'package:PiliPlus/pages/dynamics_create/view.dart';
import 'package:PiliPlus/pages/home/view.dart';
import 'package:PiliPlus/pages/main/controller.dart';
import 'package:PiliPlus/pages/mine/controller.dart';
import 'package:PiliPlus/pages/mine/view.dart'
    show mineHeaderActions, runMineHeaderAction;
import 'package:PiliPlus/utils/ios/native_page_actions.dart';
import 'package:PiliPlus/utils/android/bindings.g.dart';
import 'package:PiliPlus/utils/app_scheme.dart';
import 'package:PiliPlus/utils/desktop/tray_controller.dart';
import 'package:PiliPlus/utils/desktop/window_controller.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:PiliPlus/utils/ios/foldable_helper.dart';
import 'package:PiliPlus/utils/ios/native_tab_bar.dart';
import 'package:PiliPlus/utils/mobile_observer.dart';
import 'package:PiliPlus/utils/platform_utils.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/theme_utils.dart';
import 'package:PiliPlus/utils/update.dart';
import 'package:flutter/services.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nativeapi/nativeapi.dart' as nativeapi;

class MainApp extends StatefulWidget {
  const MainApp({super.key});

  @override
  State<MainApp> createState() => _MainAppState();
}

class _MainAppState extends PopScopeState<MainApp>
    with RouteAware, RouteAwareMixin, WidgetsBindingObserver {
  final _mainController = Get.put(MainController());
  late EdgeInsets _padding;
  late ColorScheme _colorScheme;
  // 切换状态栏导航与其他布局时保留页面状态
  final _bodyKey = GlobalKey();
  Brightness? _brightness;
  ModalRoute<dynamic>? _homeRoute;
  bool _homeToolsScheduled = false;
  Worker? _mineThemeWorker;

  @override
  bool get initCanPop => false;

  @override
  void initState() {
    super.initState();
    addObserverMobile(this);
    if (Platform.isMacOS) {
      HardwareKeyboard.instance.addHandler(_handleKeyEvent);
    }
    if (PlatformUtils.isDesktop) {
      WindowController.instance.init();
      TrayController.instance.init();
    }
    if (!Platform.isMacOS) {
      PiliScheme.init();
    }
    if (Platform.isIOS) {
      IOSNativeTabBar.rightRailDevice.addListener(_onNativeHomeChanged);
      IOSNativeTabBar.innerPortrait.addListener(_onNativeHomeChanged);
      IOSNativeTabBar.homeToolsAvailable.addListener(_onNativeHomeChanged);
      _nativeTabBarWorkers.addAll([
        ever(_mainController.selectedIndex, (_) => _scheduleHomeTools()),
        ever(
          _mainController.accountService.isLogin,
          (_) => _scheduleHomeTools(),
        ),
        ever(_mainController.msgUnReadCount, (_) => _scheduleHomeTools()),
        ever(MineController.anonymity, (_) => _scheduleHomeTools()),
        if (_mainController.hasHome)
          ever(
            _mainController.homeController.defaultSearch,
            (_) => _scheduleHomeTools(),
          ),
      ]);
      _attachNativeTabBar();
      IOSNativeTabBar.topBarRegion.addListener(_onTopBarRegion);
      if (IOSFoldableHelper.isIPhone && _mainController.hasHome) {
        final showTopBar = _mainController.homeController.showTopBar;
        _homeTopWorkers.addAll([
          ever(_mainController.selectedIndex, (_) => _syncHomeStatusBar()),
          if (_mainController.barOffset case final barOffset?)
            ever(barOffset, (_) => _syncHomeStatusBar()),
          if (showTopBar != null) ever(showTopBar, (_) => _syncHomeStatusBar()),
        ]);
      }
    }
  }

  final List<Worker> _homeTopWorkers = [];

  /// 主页面是否在最上层（没有打开二级页面）
  bool _isCurrent = true;

  /// iPhone Duo 展开竖屏：首页顶栏收起时连同顶部的状态栏一起隐藏，
  /// 和 B 站官方客户端一样；打开其他页面或切到其他标签时恢复
  void _syncHomeStatusBar({bool force = false}) {
    final main = _mainController;
    var hide = false;
    if (main.homeTopInStatusBar &&
        _isCurrent &&
        main.hasHome &&
        main.homeController.hideTopBar &&
        main.navigationBars[main.selectedIndex.value] == .home) {
      if (main.barOffset case final barOffset?) {
        hide = barOffset.value > main.topBarExtent / 2;
      } else if (main.homeController.showTopBar case final showTopBar?) {
        hide = !showTopBar.value;
      }
    }
    IOSNativeTabBar.setMainHidesStatusBar(hide, force: force);
  }

  final List<Worker> _nativeTabBarWorkers = [];

  void _onNativeHomeChanged() {
    if (!mounted) return;
    setState(_updateNavMode);
    _scheduleHomeTools();
  }

  void _scheduleHomeTools() {
    if (_homeToolsScheduled) return;
    _homeToolsScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _homeToolsScheduled = false;
      if (!mounted || _homeRoute == null) {
        return;
      }
      if (!IOSNativeTabBar.rightRailDevice.value &&
          !IOSNativeTabBar.innerPortrait.value) {
        IOSNativeTabBar.removePageActions(_homeRoute!);
        IOSNativeTabBar.setTopTabBar(visible: false);
        return;
      }
      final tab =
          _mainController.navigationBars[_mainController.selectedIndex.value];
      _syncNativeTopTabBar(tab);
      final mine = tab == .mine ? Get.putOrFind(MineController.new) : null;
      final loggedIn = _mainController.accountService.isLogin.value;
      final tools = nativeTabTools(
        loggedIn: loggedIn || (mine != null && !_mainController.hasHome),
        unread: loggedIn ? _mainController.msgUnReadCount.value : null,
        badgeMode: _mainController.msgBadgeMode,
      );
      if (mine != null && _mineThemeWorker == null) {
        _mineThemeWorker = ever(mine.themeType, (_) => _scheduleHomeTools());
        _nativeTabBarWorkers.add(_mineThemeWorker!);
      }
      final searchHint =
          _mainController.hasHome &&
              _mainController.homeController.enableSearchWord &&
              _mainController.homeController.defaultSearch.value.isNotEmpty
          ? _mainController.homeController.defaultSearch.value
          : '搜索';
      IOSNativeTabBar.setPageActions(
        route: _homeRoute!,
        homeTools: true,
        actions: [
          if (tab == .home || (mine != null && !_mainController.hasHome))
            for (final tool in tools)
              NativePageAction(
                id: tool.id,
                title: tool.id == 'search' ? searchHint : tool.title,
                badge: tool.badge,
                symbol: tool.symbol,
                image: tool.image,
                group: tool.group,
              ),
          if (mine != null) ...mineHeaderActions(mine),
          if (tab == .dynamics)
            const NativePageAction(
              id: 'publishDynamic',
              title: '发布动态',
              symbol: 'plus',
            ),
        ],
        onAction: (id) async {
          if (!mounted ||
              !(_homeRoute?.isCurrent ?? false) ||
              _isCovered ||
              _mainController.navigationBars[_mainController
                      .selectedIndex
                      .value] !=
                  tab)
            return;
          switch (id) {
            case 'search':
              Get.toNamed(
                '/search',
                parameters:
                    _mainController.hasHome &&
                        _mainController.homeController.enableSearchWord
                    ? {
                        'hintText':
                            _mainController.homeController.defaultSearch.value,
                      }
                    : null,
              );
            case 'notifications':
              if (!_mainController.accountService.isLogin.value) {
                Get.toNamed('/loginPage');
                return;
              }
              _mainController
                ..clearUnreadMsg()
                ..lastCheckUnreadAt = DateTime.now().millisecondsSinceEpoch;
              Get.toNamed('/whisper');
            case 'publishDynamic':
              CreateDynPanel.onCreateDyn(context);
            default:
              if (mine != null) {
                await runMineHeaderAction(context, mine, id);
              }
          }
        },
      );
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _syncNativeTopTabBar(NavigationBarType tab) {
    if (!IOSNativeTabBar.enabled ||
        (!IOSNativeTabBar.rightRailDevice.value &&
            !IOSNativeTabBar.innerPortrait.value)) {
      return;
    }
    if (tab == NavigationBarType.home && _mainController.hasHome) {
      final home = _mainController.homeController;
      if (home.tabs.length > 1) {
        IOSNativeTabBar.setTopTabBar(
          visible: true,
          group: 'home',
          titles: [for (final t in home.tabs) t.label],
          selected: home.tabController.index,
        );
      } else {
        IOSNativeTabBar.setTopTabBar(visible: false);
      }
    } else if (tab == NavigationBarType.dynamics && _mainController.hasDyn) {
      final dyn = _mainController.dynamicController;
      final pos = dyn.upPanelPosition;
      IOSNativeTabBar.setTopTabBar(
        visible: true,
        group: 'dynamics',
        titles: [for (final t in DynamicsTabType.values) t.label],
        selected: dyn.tabController.index,
        leadingInset: pos == UpPanelPosition.leftDrawer ? 48 : 0,
        trailingInset: pos == UpPanelPosition.rightDrawer ? 48 : 0,
      );
    } else {
      IOSNativeTabBar.setTopTabBar(visible: false);
    }
  }

  Future<void> _attachNativeTabBar() async {
    final tabs = _mainController.navigationBars;
    IOSNativeTabBar.canChangeNativeTab = () =>
        !SmartDialog.checkExist(tag: Update.dialogTag);
    final attached = await IOSNativeTabBar.attach(
      tabs: [for (final tab in tabs) (id: tab.name, title: tab.label)],
      selected: _mainController.selectedIndex.value,
      onSelect: _onSelectNativeTab,
    );
    if (!attached || !mounted) return;
    _nativeTabBarWorkers.addAll([
      ever(_mainController.selectedIndex, IOSNativeTabBar.setSelected),
      ever(_mainController.dynCount, (int count) {
        final index = tabs.indexOf(.dynamics);
        if (index == -1) return;
        IOSNativeTabBar.setBadge(
          index,
          count > 0 && _mainController.dynamicBadgeMode != .hidden
              ? (_mainController.dynamicBadgeMode == .number ? '$count' : '')
              : null,
        );
      }),
    ]);
    setState(() {
      _mainController.useNativeTabBar = true;
      _updateNavMode();
    });
    _scheduleHomeTools();
  }

  /// 主页面上面是否什么都没盖着，弹窗也算盖着（[_isCurrent] 只看页面）。
  /// 不用 ModalRoute.of：它会让整个主页面在每次打开、关闭弹窗时重建
  bool get _isCurrentRoute =>
      IOSNativeTabBar.navigationObserver.pageOf(context)?.isCurrent ?? true;

  /// 「发现新版本」是浮层，不是路由，要另外判断
  bool get _isCovered =>
      !_isCurrentRoute || SmartDialog.checkExist(tag: Update.dialogTag);

  /// 系统标签栏在 Flutter 视图外面，弹窗的遮罩挡不住它。开着弹窗时不切换页面，
  /// 把系统标签栏已经改掉的选中改回来
  void _onSelectNativeTab(int index) {
    if (!mounted) return;
    if (!_isCovered) {
      _mainController.setIndex(index);
    } else {
      IOSNativeTabBar.setSelected(_mainController.selectedIndex.value);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _padding = MediaQuery.viewPaddingOf(context);
    _colorScheme = ColorScheme.of(context);
    final brightness = _colorScheme.brightness;
    NetworkImgLayer.reduce =
        NetworkImgLayer.reduceLuxColor != null && brightness.isDark;
    if (PlatformUtils.isDesktop) {
      if (_brightness != brightness) {
        _brightness = brightness;
        nativeapi.Application.instance.setBrightness(
          brightness == .dark ? .dark : .light,
        );
      }
    }
    _updateNavMode();
    _homeRoute = ModalRoute.of(context);
    IOSNativeTabBar.setSurfaceAppearance(
      color: Theme.of(context).canvasColor.toARGB32(),
      dark: _colorScheme.brightness == Brightness.dark,
      followSystem: ThemeUtils.themeMode == ThemeMode.system,
      accent: _colorScheme.primary.toARGB32(),
      onAccent: _colorScheme.onPrimary.toARGB32(),
    );
    _scheduleHomeTools();
  }

  void _updateNavMode() {
    // iPhone Duo 的系统状态栏位于右侧竖条（安全区约 84pt），导航放入其中；
    // 普通 iPhone 横屏时灵动岛一侧的安全区约 60pt，不会触发。_padding 已除以
    // 界面缩放，换算回原生 pt 再比较，否则缩小界面后普通 iPhone 也会被误认
    _mainController.useStatusBarNav =
        !_mainController.useNativeTabBar &&
        !_mainController.useSideBar &&
        IOSFoldableHelper.isIPhone &&
        _mainController.navigationBars.length > 1 &&
        math.max(_padding.right, _padding.left) * Pref.uiScale >=
            IOSNativeTabBar.verticalBarMinInset;
    // 系统标签栏、竖状态栏或右侧竖栏设备接管导航时，useBottomNav 恒为真（见 MainController.useBottomNav）
    if (!_mainController.useSideBar) {
      _mainController.isPortrait = MediaQuery.isPortraitOf(context);
    }
    _updateHomeTop();
  }

  /// iPhone Duo 展开竖屏时状态栏只占顶部右上角，首页的头像、搜索和消息放进
  /// 这一行（见 [HomePage]），位置用系统给的 [IOSNativeTabBar.topBarRegion]。
  /// 普通 iPhone 的最短边不到 600，不会触发
  void _updateHomeTop() {
    // 展开与否按实际尺寸判断，和其他地方一致；MediaQuery 的尺寸已除以界面
    // 缩放，只用来比较横竖，读它也让开合、旋转时重新判断
    final size = MediaQuery.sizeOf(context);
    final region = IOSNativeTabBar.topBarRegion.value;
    final innerPortraitNative =
        IOSNativeTabBar.enabled && IOSNativeTabBar.innerPortrait.value;
    final homeTop =
        !innerPortraitNative &&
        region != null &&
        region.height >= region.padding.top + region.extent &&
        IOSFoldableHelper.isIPhone &&
        _mainController.useBottomNav &&
        !_mainController.useStatusBarNav &&
        size.height > size.width &&
        IOSFoldableHelper.isUnfolded;
    final next = homeTop ? region : null;
    final changed = homeTop != _mainController.homeTopInStatusBar;
    // 首页监听它，开合、旋转时即使首页自己没有重建也会切换顶栏
    _mainController
      ..homeTopBar.value = next
      ..topBarExtent = next?.height ?? Style.topBarHeight;
    if (changed) {
      // 换了布局，顶栏和底栏重新显示。不能在构建过程中改
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _mainController
          ..barOffset?.value = 0.0
          ..showBottomBar?.value = true
          ..setSearchBar();
        _syncHomeStatusBar(force: true);
      });
    }
    _mainController.homeToolsPlacement.value = innerPortraitNative
        ? HomeToolsPlacement.rightRail
        : next != null
        ? HomeToolsPlacement.top
        : resolveHomeToolsPlacement(
            useBottomNav: _mainController.useBottomNav,
            nativeToolsAvailable: IOSNativeTabBar.homeToolsAvailable.value,
          );
  }

  /// 系统给的顶栏位置晚于布局到达（要等原生层布局完成）
  void _onTopBarRegion() {
    if (mounted) setState(_updateNavMode);
  }

  // 系统标签栏的隐藏和恢复由 IOSNativeTabBar.navigationObserver 负责：这里只能
  // 收到 GetX 页面的通知，图片查看器等其他页面盖在主页上时收不到
  @override
  void didPopNext() {
    _isCurrent = true;
    IOSNativeTabBar.setHidden(false);
    IOSNativeTabBar.setTopTabBarCollapsed(false);
    _syncHomeStatusBar(force: true);
    addObserverMobile(this);
    _mainController
      ..checkUnreadDynamic()
      ..checkDefaultSearch(true)
      ..checkUnread(_mainController.useBottomNav);
    super.didPopNext();
    _scheduleHomeTools();
  }

  @override
  void didPushNext() {
    // 原生层保留一级导航实例，用路由动画驱动遮盖层。
    IOSNativeTabBar.setHidden(true);
    _isCurrent = false;
    _syncHomeStatusBar(force: true);
    removeObserverMobile(this);
    super.didPushNext();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _mainController
        ..checkUnreadDynamic()
        ..checkDefaultSearch(true)
        ..checkUnread(_mainController.useBottomNav);
    }
  }

  @override
  void dispose() {
    if (Platform.isIOS) {
      IOSNativeTabBar.rightRailDevice.removeListener(_onNativeHomeChanged);
      IOSNativeTabBar.innerPortrait.removeListener(_onNativeHomeChanged);
      IOSNativeTabBar.homeToolsAvailable.removeListener(_onNativeHomeChanged);
    }
    if (_homeRoute case final route?) IOSNativeTabBar.removePageActions(route);
    if (Platform.isMacOS) {
      HardwareKeyboard.instance.removeHandler(_handleKeyEvent);
    }
    if (PlatformUtils.isDesktop) {
      WindowController.instance.dispose();
      TrayController.instance.dispose();
    }
    removeObserverMobile(this);
    for (final worker in _nativeTabBarWorkers) {
      worker.dispose();
    }
    for (final worker in _homeTopWorkers) {
      worker.dispose();
    }
    IOSNativeTabBar.topBarRegion.removeListener(_onTopBarRegion);
    PiliScheme.listener?.cancel();
    GStorage.close();
    super.dispose();
  }

  bool _handleKeyEvent(KeyEvent event) {
    return event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyR &&
        HardwareKeyboard.instance.isMetaPressed &&
        _mainController.refreshRecommendations();
  }

  @pragma('vm:prefer-inline')
  static void _onBack() {
    if (Platform.isAndroid) {
      AndroidHelper.back();
    }
  }

  @override
  void onPopInvokedWithResult(bool didPop, Object? result) {
    if (_mainController.directExitOnBack) {
      _onBack();
    } else {
      if (_mainController.selectedIndex.value != 0) {
        _mainController
          ..setIndex(0)
          ..barOffset?.value = 0.0
          ..showBottomBar?.value = true
          ..setSearchBar();
      } else {
        _onBack();
      }
    }
  }

  Widget? get _bottomNav {
    Widget? bottomNav;
    if (_mainController.navigationBars.length > 1) {
      if (_mainController.floatingNavBar) {
        bottomNav = Obx(
          () => FloatingNavigationBar(
            onDestinationSelected: _mainController.setIndex,
            selectedIndex: _mainController.selectedIndex.value,
            destinations: _mainController.navigationBars
                .map(
                  (e) => FloatingNavigationDestination(
                    label: e.label,
                    icon: _buildIcon(type: e),
                    selectedIcon: _buildIcon(type: e, selected: true),
                  ),
                )
                .toList(),
          ),
        );
      } else if (_mainController.enableMYBar) {
        bottomNav = Obx(
          () => NavigationBar(
            maintainBottomViewPadding: true,
            onDestinationSelected: _mainController.setIndex,
            selectedIndex: _mainController.selectedIndex.value,
            destinations: _mainController.navigationBars
                .map(
                  (e) => NavigationDestination(
                    label: e.label,
                    icon: _buildIcon(type: e),
                    selectedIcon: _buildIcon(type: e, selected: true),
                  ),
                )
                .toList(),
          ),
        );
      } else {
        bottomNav = Obx(
          () => BottomNavigationBar(
            currentIndex: _mainController.selectedIndex.value,
            onTap: _mainController.setIndex,
            iconSize: 16,
            selectedFontSize: 12,
            unselectedFontSize: 12,
            type: .fixed,
            items: _mainController.navigationBars
                .map(
                  (e) => BottomNavigationBarItem(
                    label: e.label,
                    icon: _buildIcon(type: e),
                    activeIcon: _buildIcon(type: e, selected: true),
                  ),
                )
                .toList(),
          ),
        );
      }

      if (_mainController.hideBottomBar) {
        if (_mainController.barOffset case final barOffset?) {
          return Obx(
            () => FractionalTranslation(
              translation: Offset(
                0.0,
                barOffset.value / _mainController.topBarExtent,
              ),
              child: bottomNav,
            ),
          );
        }
        if (_mainController.showBottomBar case final showBottomBar?) {
          return Obx(
            () => AnimatedSlide(
              curve: Curves.easeInOutCubicEmphasized,
              duration: const Duration(milliseconds: 500),
              offset: Offset(0, showBottomBar.value ? 0 : 1),
              child: bottomNav,
            ),
          );
        }
      }
    }

    return bottomNav;
  }

  Widget _statusBarNav() {
    return MediaQuery.removePadding(
      context: context,
      removeLeft: true,
      removeTop: true,
      removeRight: true,
      child: Obx(
        () => NavigationRail(
          minWidth: _padding.right,
          groupAlignment: 0.0,
          labelType: _mainController.hideSideBarLabel ? .none : .all,
          backgroundColor: Colors.transparent,
          onDestinationSelected: _mainController.setIndex,
          selectedIndex: _mainController.selectedIndex.value,
          destinations: _mainController.navigationBars
              .map(
                (e) => NavigationRailDestination(
                  label: Text(e.label),
                  icon: _buildIcon(type: e),
                  selectedIcon: _buildIcon(type: e, selected: true),
                ),
              )
              .toList(),
        ),
      ),
    );
  }

  Widget _sideBar() {
    if (_mainController.navigationBars.length > 1) {
      if (MediaQuery.isTabletOf(context) && _mainController.optTabletNav) {
        return Padding(
          padding: const .only(top: 25),
          child: MediaQuery.removePadding(
            context: context,
            removeRight: true,
            child: Obx(
              () => DrawerTheme(
                data: DrawerThemeData(
                  width:
                      (_mainController.hideSideBarLabel ? 80 : 130) +
                      _padding.left,
                ),
                child: NavigationDrawer(
                  /// apply `lib/scripts/navigation_drawer.patch`
                  flex: 5,
                  backgroundColor: Colors.transparent,
                  onDestinationSelected: _mainController.setIndex,
                  selectedIndex: _mainController.selectedIndex.value,
                  header: Expanded(flex: 4, child: userAndSearchVertical()),
                  tilePadding: const .symmetric(vertical: 5, horizontal: 12),
                  indicatorShape: _mainController.hideSideBarLabel
                      ? const RoundedRectangleBorder(
                          borderRadius: .all(.circular(12)),
                        )
                      : const RoundedRectangleBorder(
                          borderRadius: .all(.circular(16)),
                        ),
                  children: _mainController.navigationBars
                      .map(
                        (e) => NavigationDrawerDestination(
                          label: _mainController.hideSideBarLabel
                              ? Semantics(
                                  label: e.label,
                                  child: const SizedBox.shrink(),
                                )
                              : Text(e.label),
                          icon: _buildIcon(type: e),
                          selectedIcon: _buildIcon(type: e, selected: true),
                        ),
                      )
                      .toList(),
                ),
              ),
            ),
          ),
        );
      }
      return Obx(
        () => NavigationRail(
          groupAlignment: 0.5,
          labelType: _mainController.hideSideBarLabel ? .none : .selected,
          leading: userAndSearchVertical(),
          backgroundColor: Colors.transparent,
          onDestinationSelected: _mainController.setIndex,
          selectedIndex: _mainController.selectedIndex.value,
          destinations: _mainController.navigationBars
              .map(
                (e) => NavigationRailDestination(
                  label: Text(e.label),
                  icon: _buildIcon(type: e),
                  selectedIcon: _buildIcon(type: e, selected: true),
                ),
              )
              .toList(),
        ),
      );
    }
    return Container(
      width: 80,
      margin: .only(top: 12 + _padding.top, left: _padding.left),
      child: userAndSearchVertical(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = _mainController.navigationBars.map((tab) {
      final inStatusRow =
          _mainController.homeTopInStatusBar &&
          [
            NavigationBarType.home,
            NavigationBarType.dynamics,
            NavigationBarType.mine,
          ].contains(tab);
      final usesNativeTopBar = IOSNativeTabBar.usesNativeTopTabBar(context);
      final isInnerPortrait = IOSNativeTabBar.isInnerPortraitMode(context);
      final top =
          !_mainController.useBottomNav ||
              _mainController.useStatusBarNav ||
              inStatusRow ||
              isInnerPortrait
          ? 0.0
          : tab == NavigationBarType.home
          ? homePageTopSpacing(
              _padding.top,
              _mainController.homeToolsPlacement.value,
              alreadyNormalized:
                  RailViewportScope.of(context)?.normalizedTop ?? false,
            )
          : tab == NavigationBarType.dynamics && usesNativeTopBar
          ? 0.0
          : _padding.top;
      return Padding(
        padding: EdgeInsets.only(top: top),
        child: ClipRect(
          clipper: const _ClipAbove(),
          child: RepaintBoundary(child: tab.page),
        ),
      );
    }).toList();
    Widget child;
    if (_mainController.mainTabBarView) {
      child = RailTabBarView(
        controller: _mainController.controller,
        physics: const NeverScrollableScrollPhysics(),
        scrollDirection: _mainController.useBottomNav ? .horizontal : .vertical,
        children: pages,
      );
    } else if (_mainController.nativeTabBarTakesOver) {
      child = _AnimatedMainTabStack(
        selectedIndex: _mainController.selectedIndex,
        children: pages,
      );
    } else {
      child = RailPageView(
        controller: _mainController.controller,
        physics: const NeverScrollableScrollPhysics(),
        children: pages,
      );
    }
    child = KeyedSubtree(key: _bodyKey, child: child);

    Widget? sideBar;
    Widget? bottomNav;
    final EdgeInsets padding;
    if (_mainController.useStatusBarNav) {
      child = Material(
        child: Row(
          children: [
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeRight: true,
                child: Padding(
                  padding: .only(left: _padding.left),
                  child: child,
                ),
              ),
            ),
            _statusBarNav(),
          ],
        ),
      );
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: _systemUiOverlayStyle,
        child: child,
      );
    } else if (_mainController.useBottomNav) {
      bottomNav = _mainController.useNativeTabBar ? null : _bottomNav;
      if (bottomNav != null) {
        bottomNav = MediaQuery.removePadding(
          context: context,
          removeTop: true,
          child: bottomNav,
        );
      }
      padding = _padding.copyWith(top: 0, bottom: 0);
    } else {
      sideBar = DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(
              color: _colorScheme.outline.withValues(alpha: 0.06),
            ),
          ),
        ),
        child: _sideBar(),
      );
      padding = .only(right: _padding.right);
    }

    child = Material(
      child: MainLayout(
        sideBar: sideBar,
        bottomNav: bottomNav,
        body: Padding(padding: padding, child: child),
      ),
    );

    if (IOSNativeTabBar.rightRailDevice.value &&
        _mainController.useNativeTabBar) {
      child = ValueListenableBuilder(
        valueListenable: IOSNativeTabBar.pageSurfaceRaised,
        builder: (_, raised, child) =>
            NativeRootSurface(raised: raised, child: child!),
        child: child,
      );
    }
    if (PlatformUtils.isMobile) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: _systemUiOverlayStyle,
        child: child,
      );
    }

    return child;
  }

  SystemUiOverlayStyle get _systemUiOverlayStyle => SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarBrightness: _colorScheme.brightness,
    statusBarIconBrightness: _colorScheme.brightness.reverse,
    systemStatusBarContrastEnforced: false,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: _colorScheme.brightness.reverse,
  );

  Widget _buildIcon({required NavigationBarType type, bool selected = false}) {
    final icon = selected ? type.selectIcon : type.icon;
    return type == .dynamics
        ? Obx(() {
            final dynCount = _mainController.dynCount.value;
            return Badge(
              isLabelVisible: dynCount > 0,
              label: _mainController.dynamicBadgeMode == .number
                  ? Text(dynCount.toString())
                  : null,
              padding: const .symmetric(horizontal: 6),
              child: icon,
            );
          })
        : icon;
  }

  Widget userAndSearchVertical() {
    return Column(
      children: [
        userAvatar(colorScheme: _colorScheme, mainController: _mainController),
        const SizedBox(height: 8),
        msgBadge(_mainController),
        IconButton(
          tooltip: '搜索',
          icon: const Icon(Icons.search_outlined, semanticLabel: '搜索'),
          onPressed: () => Get.toNamed('/search'),
        ),
      ],
    );
  }
}

/// Smooth crossfade + subtle rail-aligned vertical glide between kept-alive
/// root tabs (Home / Dynamics / Mine) without flashing intermediate pages.
class _AnimatedMainTabStack extends StatefulWidget {
  const _AnimatedMainTabStack({
    required this.selectedIndex,
    required this.children,
  });

  final RxInt selectedIndex;
  final List<Widget> children;

  @override
  State<_AnimatedMainTabStack> createState() => _AnimatedMainTabStackState();
}

class _AnimatedMainTabStackState extends State<_AnimatedMainTabStack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _anim,
    curve: Curves.easeOutCubic,
  );
  late final Set<int> _activated;
  late int _currentIndex;
  int? _previousIndex;
  int _direction = 1;
  Worker? _worker;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.selectedIndex.value;
    _activated = {_currentIndex};
    _worker = ever(widget.selectedIndex, _onIndexChanged);
    _anim.addStatusListener((status) {
      if (status == AnimationStatus.completed && _previousIndex != null) {
        if (mounted) {
          setState(() => _previousIndex = null);
        }
      }
    });
  }

  void _onIndexChanged(int next) {
    if (!mounted || next == _currentIndex) return;
    setState(() {
      _direction = next > _currentIndex ? 1 : -1;
      _previousIndex = _currentIndex;
      _currentIndex = next;
      _activated.add(next);
    });
    _anim.forward(from: 0);
  }

  @override
  void dispose() {
    _worker?.dispose();
    _curve.dispose();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      builder: (context, _) {
        final t = _curve.value;
        final animating = _previousIndex != null && t < 1;
        return Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < widget.children.length; i++)
              if (_activated.contains(i)) _buildPage(i, t, animating),
          ],
        );
      },
    );
  }

  Widget _buildPage(int index, double t, bool animating) {
    final isCurrent = index == _currentIndex;
    final isPrevious = animating && index == _previousIndex;
    final visible = isCurrent || isPrevious;
    final double opacity;
    final double dy;
    if (animating) {
      if (isCurrent) {
        opacity = t;
        dy = (1 - t) * 14 * _direction;
      } else if (isPrevious) {
        opacity = 1 - t;
        dy = -t * 10 * _direction;
      } else {
        opacity = 0;
        dy = 0;
      }
    } else {
      opacity = isCurrent ? 1 : 0;
      dy = 0;
    }
    // Keep wrapper hierarchy constant across idle and animating frames so
    // Flutter preserves each root tab's State and top-bar handlers intact.
    return Offstage(
      offstage: !visible,
      child: TickerMode(
        enabled: isCurrent,
        child: IgnorePointer(
          ignoring: !isCurrent,
          child: Opacity(
            opacity: opacity,
            child: Transform.translate(
              offset: Offset(0, dy),
              child: widget.children[index],
            ),
          ),
        ),
      ),
    );
  }
}

/// 只裁掉页面顶边以上的部分。页面在里面让开顶部安全区，原来外层的页面容器从
/// 状态栏下面开始，会裁掉往上收起的顶栏；现在容器从屏幕顶边开始（iPhone Duo
/// 展开竖屏时首页要画进状态栏那一行），由这里补上。左右不裁，页面里左右滑动的
/// 内容要能延伸到竖状态栏下面
class _ClipAbove extends CustomClipper<Rect> {
  const _ClipAbove();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-size.width, 0, size.width * 2, size.height * 2);

  @override
  bool shouldReclip(_ClipAbove oldClipper) => false;
}
