import 'dart:async' show scheduleMicrotask, StreamSubscription;

import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';

import 'package:PiliPlus/utils/ios/native_navigation_batch.dart';
import 'package:PiliPlus/utils/ios/native_navigation_observer.dart';
import 'package:PiliPlus/utils/ios/foldable_helper.dart';
import 'package:PiliPlus/utils/ios/vertical_bar_owner.dart';
import 'package:PiliPlus/common/widgets/rail_page_view.dart';
import 'package:PiliPlus/utils/ios/native_page_actions.dart';
import 'package:PiliPlus/utils/ios/native_comment_actions.dart';
import 'package:PiliPlus/common/widgets/home_tools_slot.dart';

import 'dart:io' show Platform;
import 'dart:math' show max;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// iOS 26+ iPhone 上用系统液态玻璃标签栏作为主导航（见 ios/Runner/SceneDelegate.swift）。
///
/// 原生层不可用时（系统版本过低、非 iPhone）[attach] 返回 false，
/// 继续由 Flutter 绘制导航。
abstract final class IOSNativeTabBar {
  static final navigationObserver = NativeNavigationObserver(
    onCanGoBackChanged: setCanGoBack,
    onTopRouteChanged: setTopRoute,
    onRailTransition: (state) => setRailTransition(state.toMap()),
    onModalOverlayChanged: setModalOverlayVisible,
  );

  static bool get isAvailable =>
      Platform.isIOS &&
      IOSFoldableHelper.isIPhone &&
      IOSFoldableHelper.systemMajorVersion >= 26;

  static bool hidesPageBackButton(BuildContext context) =>
      NativeBackScope.isVisible(context) && ModalRoute.of(context) is PageRoute;

  static const _channel = MethodChannel('piliplus/native_tab_bar');
  static final topBarRegion = ValueNotifier<TopBarRegion?>(null);

  /// 原生层最近一次发来的 [topBarRegion]（原生 pt），和换算它时的界面缩放
  static Object? _nativeTopBarRegion;
  static double? _topBarRegionScale;

  /// 收到原生层发来的 [topBarRegion]
  @visibleForTesting
  static void setTopBarRegion(Object? value) {
    _nativeTopBarRegion = value;
    _topBarRegionScale = Pref.uiScale;
    topBarRegion.value = TopBarRegion.fromMap(value);
  }

  /// 界面缩放变成 [scale] 时重新换算 [topBarRegion]：原生层只在原生 pt 变化时
  /// 才重发，改缩放不会触发。在 build 中调用，所以等这一帧结束再改
  static void _syncTopBarRegionScale(double scale) {
    if (_nativeTopBarRegion == null || scale == _topBarRegionScale) return;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => setTopBarRegion(_nativeTopBarRegion),
    );
  }

  static const double verticalBarMinInset = 72;

  static bool _enabled = false;
  static final enabledNotifier = ValueNotifier(false);
  static bool _canGoBack = false;
  static bool get enabled => _enabled;

  static ValueChanged<int>? _onSelect;
  static Future<bool> Function()? onReturnToRoot;
  static bool Function()? canChangeNativeTab;
  static int _selectedIndex = 0;
  static bool _selectingTab = false;
  static Future<void> Function()? onBack;
  static final backButtonVisible = ValueNotifier(false);
  static ValueNotifier<bool> get backAvailable => backButtonVisible;
  static bool _isVideoRoute = false;
  static bool get sheetUseSafeArea =>
      !_isVideoRoute && !playerFullScreen.value && !verticalBarHidden.value;

  static final _overlayInsetsChanges = Listenable.merge([
    playerFullScreen,
    verticalBarHidden,
  ]);
  static final pageActionsVisible = ValueNotifier(false);
  static final videoNavigationEnabled = ValueNotifier(false);
  static final playerFullScreen = ValueNotifier(false);

  /// Root stays in its original UIKit hierarchy at rest. During a page
  /// transition it leaves the rail transparent before the native lift.
  static final pageSurfaceRaised = ValueNotifier(false);

  static bool _modalOverlayVisible = false;
  static void setModalOverlayVisible(bool visible) {
    _modalOverlayVisible = visible;
    _comments.refresh();
    if (Platform.isIOS) {
      _navigationBatch.submit('presentation', {'modal': visible});
    }
  }

  /// Sticky for this device session, so folding/temporary bar hiding cannot
  /// re-enable the incompatible Flutter sidebar preference.
  static final rightRailDevice = ValueNotifier(false);
  static final innerPortrait = ValueNotifier(false);
  static final railSide = ValueNotifier<RailSide?>(null);
  static final railContentMargin = ValueNotifier<double>(RailSpacing.clearance);
  static final hideTopBar = ValueNotifier<bool>(Pref.hideTopBar);
  static StreamSubscription<Object?>? _hideTopBarSubscription;
  static final nativeTopTabBarTop = ValueNotifier<double?>(null);
  static final nativeTopChromeBottom = ValueNotifier<double?>(null);
  static final nativeSearchBarBottom = ValueNotifier<double?>(null);
  static final innerPortraitTopMetrics = ValueNotifier<Map<String, double>>(
    const {},
  );

  static bool get usesDuoGlassChrome =>
      _enabled && (rightRailDevice.value || innerPortrait.value);

  static Future<void> setRailContentMargin(double value) async {
    final margin = RailSpacing.normalizeClearance(value);
    await GStorage.setting.put(SettingBoxKey.railContentMargin, margin);
    railContentMargin.value = margin;
  }

  static final homeToolsVisible = ValueNotifier(false);

  /// The first native acknowledgement fixes the home layout for this session.
  /// Covering the home route must not recreate its fallback search row.
  static final homeToolsAvailable = HomeToolsAvailability();
  static final commentOwnerVisible = ValueNotifier(0);
  static final commentButtonsAvailable = ValueNotifier(false);
  static final _comments = NativeCommentActions(
    canPresent: () =>
        _enabled &&
        (rightRailDevice.value || innerPortrait.value) &&
        !playerFullScreen.value &&
        !_modalOverlayVisible,
    onChanged: (state) => _sendNavigationState('setCommentAction', state),
  );
  static bool _commentFrameScheduled = false;

  static int registerCommentButton({
    required Object source,
    required Route<dynamic> route,
    required bool Function() isVisible,
    required VoidCallback onPressed,
    required String label,
  }) {
    final owner = _comments.register(
      source: source,
      page: route,
      isVisible: isVisible,
      onPressed: onPressed,
      label: label,
    );
    _watchCommentFrames();
    WidgetsBinding.instance.ensureVisualUpdate();
    return owner;
  }

  static void unregisterCommentButton(Object source) =>
      _comments.unregister(source);

  static void _watchCommentFrames() {
    if (_commentFrameScheduled || !_comments.hasCandidates) return;
    _commentFrameScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _commentFrameScheduled = false;
      _comments.refresh();
      // Observe frames caused by navigation/scrolling without requesting idle frames.
      _watchCommentFrames();
    });
  }

  static final _pageActions = NativePageActionRegistry(
    onChanged: (state) => _sendNavigationState('setPageActions', state),
  );

  static EdgeInsets? statusBarRowPadding(
    BuildContext context,
    double toolbarHeight,
  ) {
    final region = context
        .dependOnInheritedWidgetOfExactType<TopBarRegionScope>()
        ?.notifier
        ?.value;
    if (region == null) return null;
    // 展开与否按实际尺寸判断；MediaQuery 的尺寸已除以界面缩放，只用来比较
    // 横竖，读它也让开合、旋转时重新判断
    final size = MediaQuery.sizeOf(context);
    if (size.height <= size.width || !IOSFoldableHelper.isUnfolded) return null;
    // 顶部安全区已被外层用掉（不在屏幕顶边），或状态栏已隐藏
    if (MediaQuery.paddingOf(context).top < region.height - 0.5) return null;
    return EdgeInsets.only(
      top: region.topFor(toolbarHeight),
      left: region.padding.left,
      right: region.padding.right,
    );
  }

  /// 主标题栏（高 [toolbarHeight]）离屏幕顶边的距离：展开竖屏时它放在状态栏
  /// 那一行里（见 [statusBarRowPadding]），其他时候在顶部安全区 [safeTop]
  /// 下面。自己按「顶部安全区 + 标题栏高度」排版的页面（可折叠头部的高度、
  /// 头部背景里内容的位置）用它代替顶部安全区，和标题栏对齐
  static double appBarTop(
    BuildContext context, {
    double toolbarHeight = 56,
    double? safeTop,
  }) =>
      statusBarRowPadding(context, toolbarHeight)?.top ??
      safeTop ??
      MediaQuery.paddingOf(context).top;

  /// Avoid letting the contents of a sheet or dialog apply the side insets
  /// a second time. The keyboard inset belongs to the window and is kept.
  static Widget removeSideInsets(BuildContext context, Widget child) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        padding: media.padding.copyWith(left: 0, right: 0),
        viewPadding: media.viewPadding.copyWith(left: 0, right: 0),
      ),
      child: child,
    );
  }

  /// 视频页或全屏时去掉左右安全区，让底部弹出的评论/弹幕输入面板和页面一样铺满，
  /// 不在竖栏一侧多空出一条；结构保持一致，开合或旋转时不重建输入框。
  static Widget fillHiddenBar(Widget child) => ListenableBuilder(
    listenable: _overlayInsetsChanges,
    builder: (context, child) {
      final removeSide = !sheetUseSafeArea;
      return MediaQuery.removePadding(
        context: context,
        removeLeft: removeSide,
        removeRight: removeSide,
        child: child!,
      );
    },
    child: child,
  );

  static Future<T?> showSheet<T>({
    required BuildContext context,
    required WidgetBuilder builder,
    bool isScrollControlled = false,
    bool enableDrag = true,
    BoxConstraints? constraints,
  }) {
    final navigator = Navigator.of(context);
    final localizations = MaterialLocalizations.of(context);
    final theme = Theme.of(context);
    return navigator.push(
      _SheetRoute<T>(
        builder: (context) =>
            removeSideInsets(context, Builder(builder: builder)),
        capturedThemes: InheritedTheme.capture(
          from: context,
          to: navigator.context,
        ),
        isScrollControlled: isScrollControlled,
        barrierLabel: localizations.scrimLabel,
        barrierOnTapHint: localizations.scrimOnTapHint(
          localizations.bottomSheetLabel,
        ),
        constraints: constraints,
        modalBarrierColor:
            theme.bottomSheetTheme.modalBarrierColor ??
            (theme.useMaterial3
                ? theme.colorScheme.scrim.withValues(alpha: 0.32)
                : Colors.black54),
        enableDrag: enableDrag,
      ),
    );
  }

  /// [_SheetRoute] 的安全区。竖状态栏显示时和 `useSafeArea: true` 一样让开
  /// 上、左、右，隐藏时和 `useSafeArea: false` 一样铺满，但拉到最高也不盖住
  /// 摄像头那一行（见 [sheetCameraInset]）；只改参数，不改组件结构，弹窗内容
  /// 不会重建
  static Widget _sheetSafeArea(Widget sheet) => ListenableBuilder(
    listenable: _overlayInsetsChanges,
    builder: (context, sheet) {
      final avoid = sheetUseSafeArea;
      return SafeArea(
        top: avoid,
        left: avoid,
        right: avoid,
        bottom: false,
        minimum: EdgeInsets.only(top: sheetCameraInset(context)),
        child: sheet!,
      );
    },
    child: sheet,
  );

  /// [showSheet] 的弹窗在竖状态栏隐藏时顶部要让出的高度，其他时候为 0。合上
  /// 竖屏时摄像头在屏幕右上角（距顶边约 29–66pt），原生层给的顶部安全区却是
  /// 0，拉到全高的弹窗右上角的按钮会落到摄像头下面，所以留出
  /// [verticalBarMinInset]。合上横屏时摄像头不在顶部，展开的内屏没有摄像头，
  /// 都不用留。[verticalBarHidden] 变化时要重新读
  static double sheetCameraInset(BuildContext context) {
    // 展开与否只看窗口的实际尺寸，读 sizeOf 让开合、旋转时重新判断
    final size = MediaQuery.sizeOf(context);
    if (sheetUseSafeArea ||
        size.width >= size.height ||
        IOSFoldableHelper.isUnfolded) {
      return 0;
    }
    // 原生 pt 换算成界面缩放后的逻辑像素
    final uiScale =
        MediaQuery.devicePixelRatioOf(context) /
        View.of(context).devicePixelRatio;
    return verticalBarMinInset / uiScale;
  }

  static Widget dialogSafeArea(BuildContext context, Widget dialog) =>
      ListenableBuilder(
        listenable: _overlayInsetsChanges,
        builder: (context, dialog) {
          // 竖状态栏隐藏与否组件结构都一样，只改参数：开合或全屏切换时状态会变，
          // 结构一变，对话框里有状态的内容（测速、输入框等）就会被整个重建
          final fullScreen = playerFullScreen.value;
          final centerAcrossBar =
              _isVideoRoute || fullScreen || verticalBarHidden.value;
          final padding = MediaQuery.paddingOf(context);
          // The fullscreen player's layout can disregard the physical camera
          // inset. A dialog still needs it, in the same units as its layout.
          final system = fullScreen
              ? RailViewportScope.of(context)?.systemInsets ?? EdgeInsets.zero
              : EdgeInsets.zero;
          final side = centerAcrossBar
              ? max(
                  0.0,
                  max(
                        max(padding.left, padding.right),
                        max(system.left, system.right),
                      ) -
                      _dialogSideInset,
                )
              : 0.0;
          return MediaQuery.removePadding(
            context: context,
            removeLeft: centerAcrossBar,
            removeRight: centerAcrossBar,
            child: SafeArea(
              minimum: EdgeInsets.symmetric(horizontal: side),
              child: dialog!,
            ),
          );
        },
        child: dialog,
      );

  // Matches Dialog's default horizontal insetPadding.
  static const _dialogSideInset = 40.0;

  static final VerticalBarOwner _verticalBarOwner = VerticalBarOwner(
    onChanged: (hides) {
      if (Platform.isIOS) {
        _channel.invokeMethod<void>('setLiveFullScreen', hides).ignore();
      }
    },
    schedule: (callback) {
      WidgetsBinding.instance.addPostFrameCallback((_) => callback());
      WidgetsBinding.instance.ensureVisualUpdate();
    },
    topPage: navigationObserver.topOpaquePage,
  );

  /// [page] 在最上层、要隐藏竖状态栏时调用（视频页），见 [VerticalBarOwner]。
  /// [statusBar] 同 [setHidesVerticalBar]。
  ///
  /// [page] 是 [State] 时只在它所在的页面处于最上层期间生效：从它的弹窗里打开
  /// 别的页面时恢复显示，回来后自动再隐藏
  static void claimVerticalBar(Object page, {bool statusBar = false}) =>
      _verticalBarOwner.claim(
        page,
        route: page is State && page.mounted
            ? navigationObserver.pageOf(page.context)
            : null,
        statusBar: statusBar,
      );

  /// [page] 被弹出、被盖住或销毁时调用。这一帧之后没有别的页面接着隐藏时，
  /// 才恢复显示（顶部的状态栏也一起恢复）
  static void releaseVerticalBar(Object page) =>
      _verticalBarOwner.release(page);

  static bool? _mainHidesStatusBar;
  static void setMainHidesStatusBar(bool hides, {bool force = false}) {
    if (!Platform.isIOS || (!force && hides == _mainHidesStatusBar)) return;
    _mainHidesStatusBar = hides;
    _channel.invokeMethod('setMainHidesStatusBar', hides).ignore();
  }

  static void setTopRoute(Route<dynamic>? route) {
    _comments.setTopPage(route);
    _activeSearchRoute = route;
    _syncSearchBar();
    final path = Uri.tryParse(route?.settings.name ?? '')?.path;
    _isVideoRoute =
        route is PageRoute && {'/videoV', '/VideoDetailPageV'}.contains(path);
    if (!_isVideoRoute && playerFullScreen.value) setFullScreen(false);
    _pageActions.setTopPage(
      route,
      // Home belongs only to the two video-detail route names above.
      backOnly: !_isVideoRoute,
      initialActions: _isVideoRoute
          ? const [
              NativePageAction(id: 'home', title: '返回主页'),
              NativePageAction(id: 'fullscreen', title: '全屏'),
            ]
          : const [],
      initialVideo: _isVideoRoute
          ? const NativeVideoChrome(
              controlsVisible: false,
              fullScreen: false,
              locked: false,
            )
          : null,
    );
  }

  static void setPageActions({
    required Route<dynamic> route,
    required List<NativePageAction> actions,
    required NativePageActionHandler onAction,
    NativeVideoChrome? video,
    bool homeTools = false,
  }) => _pageActions.register(
    page: route,
    actions: actions,
    handler: onAction,
    video: video,
    homeTools: homeTools,
  );

  static void removePageActions(Route<dynamic> route) =>
      _pageActions.unregister(route);

  static bool hasNativeActions(BuildContext context) =>
      NativePageActionsScope.isVisible(context) &&
      (ModalRoute.of(context)?.isCurrent ?? false);

  static bool usesNativeVideoNavigation(BuildContext context) =>
      NativeVideoNavigationScope.isEnabled(context) &&
      (ModalRoute.of(context)?.isCurrent ?? false);

  /// Read through the scope so AppBars rebuild when UIKit moves/hides the button.
  static bool hasNativeBack(BuildContext context) =>
      NativeBackScope.isVisible(context) &&
      (ModalRoute.of(context)?.isCurrent ?? false);

  static final _navigationBatch = NativeNavigationBatch(
    schedule: (flush) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => scheduleMicrotask(flush),
      );
      WidgetsBinding.instance.ensureVisualUpdate();
    },
    onChanged: (state) => _invokeNavigation('setNavigationState', state),
  );

  static Future<void> _sendNavigationState(String method, Object value) async {
    if (!Platform.isIOS) return;
    if (method == 'setPageActions' && value is Map<String, Object>) {
      _navigationBatch.submit('page', {...value, 'canGoBack': _canGoBack});
    } else if (method == 'setCommentAction' && value is Map<String, Object>) {
      _navigationBatch.submit('comment', value);
    } else {
      await _invokeNavigation(method, value);
    }
  }

  static Future<void> _invokeNavigation(String method, Object value) async {
    try {
      await _channel.invokeMethod<void>(method, value);
    } on MissingPluginException {
      // Older iOS and non-iPhone devices keep their Flutter navigation.
    }
  }

  static int _nextSearchBarOwner = 1;
  static Route<dynamic>? _activeSearchRoute;
  static final Map<int, _NativeSearchBarEntry> _searchBarsByOwner = {};
  static int? _lastSentSearchOwner;
  static bool _lastSentSearchVisible = false;
  static bool _searchSlideOutActive = false;
  static bool _searchHideScheduled = false;

  @visibleForTesting
  static bool get isSearchSlideOutActive => _searchSlideOutActive;

  @visibleForTesting
  static bool hasSearchBarForRoute(Route<dynamic>? route) {
    if (route == null) return false;
    for (final entry in _searchBarsByOwner.values) {
      if (identical(entry.route, route)) return true;
    }
    return false;
  }

  static bool shouldSlideOutSearchBar({
    required bool active,
    required bool returning,
    required Route<dynamic>? exitingRoute,
    required Route<dynamic>? destinationRoute,
  }) =>
      active &&
      returning &&
      hasSearchBarForRoute(exitingRoute) &&
      !hasSearchBarForRoute(destinationRoute);

  static int registerSearchBar({
    required Route<dynamic> route,
    required bool editable,
    required String text,
    String? hintText,
    bool showUid = false,
    bool autoFocus = false,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
    VoidCallback? onCleared,
    VoidCallback? onUidTap,
    VoidCallback? onTap,
  }) {
    final owner = _nextSearchBarOwner++;
    _searchBarsByOwner[owner] = _NativeSearchBarEntry(
      owner: owner,
      route: route,
      editable: editable,
      text: text,
      hintText: hintText ?? '搜索',
      showUid: showUid,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      onCleared: onCleared,
      onUidTap: onUidTap,
      onTap: onTap,
    );
    _syncSearchBar(focusRequest: autoFocus);
    return owner;
  }

  static void updateSearchBar(
    int owner, {
    String? text,
    String? hintText,
    bool? showUid,
    bool? editable,
    bool requestFocus = false,
    bool resignFocus = false,
  }) {
    final entry = _searchBarsByOwner[owner];
    if (entry == null) return;
    if (text != null) entry.text = text;
    if (hintText != null) entry.hintText = hintText;
    if (showUid != null) entry.showUid = showUid;
    if (editable != null) entry.editable = editable;
    _syncSearchBar(focusRequest: requestFocus, resignRequest: resignFocus);
  }

  static void unregisterSearchBar(int owner) {
    if (_searchBarsByOwner.remove(owner) != null) {
      _syncSearchBar(resignRequest: _lastSentSearchOwner == owner);
    }
  }

  static _NativeSearchBarEntry? _currentSearchBarEntry() {
    final active = _activeSearchRoute;
    if (active != null) {
      for (final entry in _searchBarsByOwner.values) {
        if (identical(entry.route, active)) return entry;
      }
      return null;
    }
    for (final entry in _searchBarsByOwner.values) {
      if (entry.route.isCurrent) return entry;
    }
    return null;
  }

  static void _scheduleDeferredSearchBarHide() {
    if (_searchHideScheduled) return;
    _searchHideScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _searchHideScheduled = false;
      _syncSearchBar(immediateHide: true);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  static void _syncSearchBar({
    bool focusRequest = false,
    bool resignRequest = false,
    bool immediateHide = false,
  }) {
    if (!isAvailable) return;
    final entry = _currentSearchBarEntry();
    final visible = entry != null && usesDuoGlassChrome;
    if (!visible) {
      if (!_lastSentSearchVisible && !resignRequest) return;
      // While the exiting search page is sliding offscreen to a non-search
      // route, keep the native search bar mounted so UIKit translates it 1:1
      // with the page and hides it cleanly once the transition settles.
      if (_searchSlideOutActive && !immediateHide) {
        return;
      }
      // Coalesce hiding across one frame so pushing Search -> SearchResult
      // does not emit a transient visible=false before SearchResult registers
      // its own search bar in didChangeDependencies on the same frame.
      if (!immediateHide && _lastSentSearchVisible) {
        _scheduleDeferredSearchBarHide();
        return;
      }
      _lastSentSearchVisible = false;
      _lastSentSearchOwner = null;
      _invokeNavigation('setSearchBar', {
        'visible': false,
        'owner': 0,
        'resignRequest': true,
      });
      return;
    }
    _searchHideScheduled = false;
    _lastSentSearchVisible = true;
    _lastSentSearchOwner = entry.owner;
    _invokeNavigation('setSearchBar', {
      'visible': true,
      'owner': entry.owner,
      'editable': entry.editable,
      'text': entry.text,
      'hint': entry.hintText,
      'showUid': entry.showUid,
      'focusRequest': focusRequest,
      'resignRequest': resignRequest,
    });
  }

  static Map<String, Object>? _surfaceAppearance;
  static void setSurfaceAppearance({
    required int color,
    required bool dark,
    required bool followSystem,
    int? accent,
    int? onAccent,
  }) {
    if (!isAvailable) return;
    final previous = _surfaceAppearance;
    if (previous?['color'] == color &&
        previous?['dark'] == dark &&
        previous?['followSystem'] == followSystem &&
        previous?['accent'] == accent &&
        previous?['onAccent'] == onAccent) {
      return;
    }
    _surfaceAppearance = {
      'color': color,
      'dark': dark,
      'followSystem': followSystem,
      'accent': ?accent,
      'onAccent': ?onAccent,
    };
    _invokeNavigation('setSurfaceAppearance', _surfaceAppearance!);
  }

  static void setFollowSystemAppearance(bool followSystem) {
    if (!isAvailable) return;
    final previous = _surfaceAppearance;
    if (previous != null && previous['followSystem'] == followSystem) {
      return;
    }
    if (previous != null) {
      _surfaceAppearance = {
        ...previous,
        'followSystem': followSystem,
      };
    }
    _invokeNavigation('setFollowSystemAppearance', followSystem);
  }

  /// Sent directly per animation frame, ahead of the coalesced page-owner update.
  static Map<String, Object>? _pendingRailTransition;
  static bool _preparingPageSurface = false;
  static void setRailTransition(Map<String, Object> state) {
    if (!Platform.isIOS) return;
    final active = state['active'] == true;
    final returning = state['returning'] == true;
    final searchSlideOut = shouldSlideOutSearchBar(
      active: active,
      returning: returning,
      exitingRoute: navigationObserver.railRoute,
      destinationRoute: navigationObserver.railDestination,
    );
    final wasSlideOut = _searchSlideOutActive;
    _searchSlideOutActive = searchSlideOut;
    final enriched = {
      ...state,
      'searchSlideOut': searchSlideOut,
    };
    if (_preparingPageSurface) {
      _pendingRailTransition = enriched;
    } else if (active && !pageSurfaceRaised.value) {
      pageSurfaceRaised.value = true;
      _preparingPageSurface = true;
      _pendingRailTransition = enriched;
      // Paint the transparent root rail first; coalesce progress while UIKit
      // is waiting so an older first frame cannot rewind an edge swipe.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _preparingPageSurface = false;
        final pending = _pendingRailTransition;
        _pendingRailTransition = null;
        if (pending != null) _sendRailTransition(pending);
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    } else {
      _sendRailTransition(enriched);
    }
    if (wasSlideOut && !searchSlideOut) {
      _syncSearchBar(immediateHide: true);
    }
  }

  static void _sendRailTransition(Map<String, Object> state) {
    final entering = state['active'] == true && state['returning'] == false;
    final commands = entering ? _navigationBatch.takeChanges() : null;
    _invokeNavigation('setRailTransition', {
      ...state,
      if (commands != null && commands.isNotEmpty) 'navigation': commands,
    });
  }

  static void setCanGoBack(bool value) {
    // The observer publishes the route immediately afterwards. Bundle this
    // value with its commands so UIKit never animates an intermediate empty bar.
    _canGoBack = value;
  }

  static void setFullScreen(bool value) {
    playerFullScreen.value = value;
    _comments.refresh();
    _sendNavigationState('setFullScreen', value);
  }

  /// 原生容器的安全区。Flutter 视图不是窗口根控制器时拿不到系统安全区，
  /// 由原生层转发；为 null 时使用 Flutter 自己的值
  static final safeArea = ValueNotifier<EdgeInsets?>(null);

  static Future<void> init() async {
    if (!Platform.isIOS) return;
    railContentMargin.value = RailSpacing.clearance;
    hideTopBar.value = Pref.hideTopBar;
    _hideTopBarSubscription ??= GStorage.setting
        .watch(key: SettingBoxKey.hideTopBar)
        .listen((_) {
          final next = Pref.hideTopBar;
          hideTopBar.value = next;
          if (!next) {
            setTopTabBarCollapseProgress(0, animated: true);
          }
        });
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'pageAction':
          final args = Map<Object?, Object?>.from(call.arguments as Map);
          await _pageActions.handle(
            owner: args['owner'] as int,
            id: args['id'] as String,
          );
        case 'commentAction':
          await _comments.handle(call.arguments as int);
        case 'commentButtonVisible':
          final args = Map<Object?, Object?>.from(call.arguments as Map);
          commentOwnerVisible.value = args['visible'] == true
              ? args['owner'] as int
              : 0;
        case 'videoNavigationEnabled':
          videoNavigationEnabled.value = call.arguments as bool;
        case 'pageActionsVisible':
          pageActionsVisible.value = call.arguments as bool;
        case 'homeToolsVisible':
          homeToolsVisible.value = call.arguments as bool;
          homeToolsAvailable.acknowledgeVisibility(call.arguments as bool);
        case 'rightRailDevice':
          if (call.arguments == true) rightRailDevice.value = true;
          _syncSearchBar();
        case 'innerPortrait':
          innerPortrait.value = call.arguments == true;
          _syncSearchBar();
        case 'back':
          await onBack?.call();
        case 'home':
          await onReturnToRoot?.call();
        case 'pageSurfaceRaised':
          pageSurfaceRaised.value = call.arguments == true;
        case 'backButtonVisible':
          backButtonVisible.value = call.arguments as bool;
        case 'select':
          if (_selectingTab) return;
          _selectingTab = true;
          try {
            if (!navigationObserver.hasModalOverlay &&
                canChangeNativeTab?.call() != false &&
                (await onReturnToRoot?.call() ?? true)) {
              _onSelect?.call(call.arguments as int);
            } else {
              setSelected(_selectedIndex);
            }
          } finally {
            _selectingTab = false;
          }
        case 'topBarRegion':
          setTopBarRegion(call.arguments);
        case 'safeArea':
          _setSafeArea(call.arguments);
        case 'topTabSelected':
          final args = Map<Object?, Object?>.from(call.arguments as Map);
          final group = args['group'] as String?;
          final index = args['index'] as int?;
          if (group != null && index != null) {
            _topTabHandlers[group]?.onSelect(index);
          }
        case 'topTabReselected':
          final args = Map<Object?, Object?>.from(call.arguments as Map);
          final group = args['group'] as String?;
          final index = args['index'] as int?;
          if (group != null && index != null) {
            _topTabHandlers[group]?.onReselect(index);
          }
        case 'topTabBarTop':
          final top = (call.arguments as num?)?.toDouble();
          if (top != null && top.isFinite) {
            nativeTopTabBarTop.value = top;
          }
        case 'topChromeBottom':
          final bottom = (call.arguments as num?)?.toDouble();
          if (bottom != null && bottom.isFinite) {
            nativeTopChromeBottom.value = bottom;
          }
        case 'innerPortraitTopMetrics':
          if (call.arguments is Map) {
            final map = <String, double>{};
            for (final entry in (call.arguments as Map).entries) {
              if (entry.key is String && entry.value is num) {
                final v = (entry.value as num).toDouble();
                if (v.isFinite) map[entry.key as String] = v;
              }
            }
            innerPortraitTopMetrics.value = Map.unmodifiable(map);
          }
        case 'verticalBarHidden':
          verticalBarHidden.value = call.arguments as bool;
        case 'searchTextChanged':
          final args = Map<Object?, Object?>.from(call.arguments as Map);
          final owner = args['owner'] as int?;
          final text = args['text'] as String?;
          if (owner != null && text != null) {
            final entry = _searchBarsByOwner[owner];
            if (entry != null) {
              entry.text = text;
              entry.onChanged?.call(text);
            }
          }
        case 'searchSubmitted':
          final args = Map<Object?, Object?>.from(call.arguments as Map);
          final owner = args['owner'] as int?;
          final text = args['text'] as String?;
          if (owner != null && text != null) {
            final entry = _searchBarsByOwner[owner];
            if (entry != null) {
              entry.text = text;
              entry.onSubmitted?.call(text);
            }
          }
        case 'searchCleared':
          final owner = call.arguments as int?;
          if (owner != null) {
            final entry = _searchBarsByOwner[owner];
            if (entry != null) {
              entry.text = '';
              entry.onCleared?.call();
            }
          }
        case 'searchUidTapped':
          final owner = call.arguments as int?;
          if (owner != null) {
            _searchBarsByOwner[owner]?.onUidTap?.call();
          }
        case 'searchBarTapped':
          final owner = call.arguments as int?;
          if (owner != null) {
            _searchBarsByOwner[owner]?.onTap?.call();
          }
        case 'searchBarBottom':
          final bottom = (call.arguments as num?)?.toDouble();
          if (bottom != null && bottom.isFinite) {
            nativeSearchBarBottom.value = bottom;
          }
      }
    });
    try {
      _setSafeArea(await _channel.invokeMethod('getSafeArea'));
      setTopBarRegion(await _channel.invokeMethod('getTopBarRegion'));
      final capabilities = await _channel.invokeMapMethod<String, bool>(
        'getNavigationCapabilities',
      );
      if (capabilities?['verticalRail'] == true) rightRailDevice.value = true;
      if (capabilities?['innerPortrait'] == true) innerPortrait.value = true;
      if (capabilities?['commentActions'] == true) {
        commentButtonsAvailable.value = true;
      }
    } on MissingPluginException {
      // 没有原生标签栏容器
    }
  }

  static void _setSafeArea(Object? value) {
    if (value is! Map) return;
    if (value.containsKey('railSide')) {
      railSide.value = switch (value['railSide']) {
        'left' => RailSide.left,
        'right' => RailSide.right,
        _ => null,
      };
    }
    double side(String key) => (value[key] as num?)?.toDouble() ?? 0;
    safeArea.value = EdgeInsets.fromLTRB(
      side('left'),
      side('top'),
      side('right'),
      side('bottom'),
    );
  }

  static Future<bool> attach({
    required List<({String id, String title})> tabs,
    required int selected,
    required ValueChanged<int> onSelect,
  }) async {
    if (!Platform.isIOS || tabs.length < 2) return false;
    _onSelect = onSelect;
    _selectedIndex = selected;
    try {
      _enabled =
          await _channel.invokeMethod<bool>('setTabs', {
            'tabs': [
              for (final e in tabs) {'id': e.id, 'title': e.title},
            ],
            'selected': selected,
          }) ??
          false;
    } on MissingPluginException {
      _enabled = false;
    }
    enabledNotifier.value = _enabled;
    _comments.refresh();
    return _enabled;
  }

  static void setSelected(int index) {
    _selectedIndex = index;
    if (_enabled) _channel.invokeMethod('setSelected', index);
  }

  /// [value] 为 null 时隐藏角标，为空字符串时显示红点
  static void setBadge(int index, String? value) {
    if (_enabled) {
      _channel.invokeMethod('setBadge', {'index': index, 'value': value});
    }
  }

  static bool isInnerPortraitMode(BuildContext context) =>
      _enabled && (RailViewportScope.of(context)?.innerPortrait ?? innerPortrait.value);

  static bool usesNativeTopTabBar(BuildContext context) {
    if (!_enabled) return false;
    final scope = RailViewportScope.of(context);
    if (scope?.innerPortrait ?? innerPortrait.value) return true;
    return rightRailDevice.value && (scope?.normalizedTop ?? false);
  }

  /// Logical top clearance below the floating native Liquid Glass chrome.
  /// In inner-portrait mode, native reports the exact bottom edge of the top
  /// chrome (Row 1 search + Row 2 tab bar on Home; Row 1 tab bar + '+' on
  /// Dynamics; Row 1 glass button group on Mine) including Dynamic Island
  /// avoidance.
  static double nativeTopTabBarClearance(BuildContext context) {
    final scope = RailViewportScope.of(context);
    if (scope?.innerPortrait ?? innerPortrait.value) {
      final chromeBottom =
          scope?.topChromeBottom ?? nativeTopChromeBottom.value ?? 60.0;
      return (chromeBottom + 12) / Pref.uiScale;
    }
    final reportedTop = scope?.topTabBarTop;
    final topY =
        reportedTop ??
        (MediaQuery.sizeOf(context).shortestSide < 600 ? 28.0 : 12.0);
    return MediaQuery.viewPaddingOf(context).top + (topY + 34) / Pref.uiScale;
  }

  /// Logical top clearance for pages like Mine or detail overlays in inner
  /// portrait that sit below Row 1 native glass buttons.
  static double nativeTopChromeClearance(BuildContext context) {
    final scope = RailViewportScope.of(context);
    final chromeBottom =
        scope?.topChromeBottom ?? nativeTopChromeBottom.value ?? 64.0;
    return (chromeBottom + 12) / Pref.uiScale;
  }

  /// Logical top clearance below the floating native Liquid Glass search bar
  /// on Search and SearchResult pages across outer, inner-landscape, and
  /// inner-portrait postures.
  static double nativeSearchBarClearance(
    BuildContext context, {
    double extraSpacing = 12,
  }) {
    final scale = Pref.uiScale;
    final reportedBottom = nativeSearchBarBottom.value;
    if (reportedBottom != null) {
      return reportedBottom / scale + extraSpacing;
    }
    final scope = RailViewportScope.of(context);
    if (scope?.innerPortrait ?? innerPortrait.value) {
      final chromeBottom =
          scope?.topChromeBottom ?? nativeTopChromeBottom.value ?? 64.0;
      return chromeBottom / scale + extraSpacing;
    }
    final topY =
        scope?.topTabBarTop ??
        nativeTopTabBarTop.value ??
        (MediaQuery.sizeOf(context).shortestSide < 600 ? 28.0 : 12.0);
    return (topY + 44.0) / scale + extraSpacing;
  }

  /// Logical top offset of the status-bar row in inner portrait.
  static double innerPortraitRowTop(BuildContext context) {
    final scope = RailViewportScope.of(context);
    final rowY =
        scope?.innerPortraitRowY ??
        innerPortraitTopMetrics.value['rowY'] ??
        20.0;
    return rowY / Pref.uiScale;
  }

  /// Logical width reserved on the top-right corner for status icons in inner portrait.
  static double innerPortraitStatusCornerWidth(BuildContext context) {
    if (!isInnerPortraitMode(context)) return 0.0;
    final scope = RailViewportScope.of(context);
    final inset =
        scope?.innerPortraitStatusRightInset ??
        innerPortraitTopMetrics.value['statusRightInset'] ??
        140.0;
    return inset / Pref.uiScale;
  }

  /// Logical horizontal avoidance insets for floating titles inside the
  /// status-bar row on detail pages in inner portrait (clearing '<' on the left
  /// and '···' + status icons on the right).
  static EdgeInsets innerPortraitDetailTitleInsets(BuildContext context) {
    final scope = RailViewportScope.of(context);
    final leading =
        scope?.innerPortraitDetailLeadingInset ??
        innerPortraitTopMetrics.value['detailLeadingInset'] ??
        68.0;
    final trailing =
        scope?.innerPortraitDetailTrailingInset ??
        innerPortraitTopMetrics.value['detailTrailingInset'] ??
        196.0;
    return EdgeInsets.only(
      left: leading / Pref.uiScale,
      right: trailing / Pref.uiScale,
    );
  }

  /// Scroll travel in logical pixels that moves the floating top section bar
  /// from fully visible (`0.0`) to fully retracted (`1.0`), matching 1:1
  /// vertical displacement in native screen points (`topY + 46pt`).
  static double nativeTopTabBarCollapseExtent(BuildContext context) {
    final scope = RailViewportScope.of(context);
    if (scope?.innerPortrait ?? innerPortrait.value) {
      final chromeBottom =
          scope?.topChromeBottom ?? nativeTopChromeBottom.value ?? 100.0;
      return (chromeBottom + 12.0) / Pref.uiScale;
    }
    final reportedTop = scope?.topTabBarTop;
    final topY =
        reportedTop ??
        (MediaQuery.sizeOf(context).shortestSide < 600 ? 28.0 : 12.0);
    return (topY + 46.0) / Pref.uiScale;
  }

  static final Map<
    String,
    ({
      Object owner,
      ValueChanged<int> onSelect,
      ValueChanged<int> onReselect,
    })
  >
  _topTabHandlers = {};

  static void registerTopTabHandler(
    String group, {
    required Object owner,
    required ValueChanged<int> onSelect,
    required ValueChanged<int> onReselect,
  }) {
    _topTabHandlers[group] = (
      owner: owner,
      onSelect: onSelect,
      onReselect: onReselect,
    );
  }

  static void unregisterTopTabHandler(String group, {required Object owner}) {
    if (_topTabHandlers[group]?.owner == owner) {
      _topTabHandlers.remove(group);
    }
  }

  static double _topTabCollapseProgress = 0;
  static String _lastTopTabGroup = '';

  static double get topTabCollapseProgress => _topTabCollapseProgress;
  static String get activeTopTabGroup => _lastTopTabGroup;

  static void setTopTabBar({
    required bool visible,
    String group = '',
    List<String> titles = const [],
    int selected = 0,
    double leadingInset = 0,
    double trailingInset = 0,
  }) {
    if (!visible || group != _lastTopTabGroup) {
      _topTabCollapseProgress = 0;
    }
    _lastTopTabGroup = visible ? group : '';
    if (!_enabled || !Platform.isIOS) return;
    _navigationBatch.submit('topTabBar', {
      'visible': visible,
      'group': group,
      'titles': titles,
      'selected': selected,
      'leadingInset': leadingInset,
      'trailingInset': trailingInset,
    });
  }

  static void setTopTabSelected({
    required String group,
    required int selected,
  }) {
    if (!_enabled || !Platform.isIOS) return;
    _invokeNavigation('setTopTabSelected', {
      'group': group,
      'selected': selected,
    });
  }

  static void setTopTabBarCollapseProgress(
    double progress, {
    bool animated = false,
  }) {
    final effective = hideTopBar.value ? progress.clamp(0.0, 1.0) : 0.0;
    final atEndpoint = effective == 0.0 || effective == 1.0;
    if (!animated &&
        (effective - _topTabCollapseProgress).abs() < 0.004 &&
        !(atEndpoint && effective != _topTabCollapseProgress)) {
      return;
    }
    if (animated && effective == _topTabCollapseProgress) {
      return;
    }
    _topTabCollapseProgress = effective;
    if (!_enabled || !Platform.isIOS) return;
    _invokeNavigation('setTopTabBarCollapse', {
      'progress': effective,
      'animated': animated,
    });
  }

  static void setTopTabBarCollapsed(bool collapsed) =>
      setTopTabBarCollapseProgress(collapsed ? 1.0 : 0.0, animated: true);

  static void setHidden(bool hidden) {
    if (_enabled) _channel.invokeMethod('setHidden', hidden);
  }

  /// Actual status-bar visibility; never use this to choose content width.
  static final verticalBarHidden = ValueNotifier(false);
}

/// [IOSNativeTabBar.showSheet] 的路由。`useSafeArea` 是构造参数，打开之后不会
/// 变；而弹窗开着时开合，视频页的竖状态栏会在“没有”和“隐藏”之间切换，所以在
/// 外面自己留安全区
class _SheetRoute<T> extends ModalBottomSheetRoute<T> {
  _SheetRoute({
    required super.builder,
    required super.capturedThemes,
    required super.isScrollControlled,
    required super.barrierLabel,
    required super.barrierOnTapHint,
    required super.constraints,
    required super.modalBarrierColor,
    required super.enableDrag,
  });

  // 先分屏（安卓折叠屏的铰链）再让开安全区，和 [ModalBottomSheetRoute] 的顺序
  // 一样；里面那层分屏随之不再起作用
  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => DisplayFeatureSubScreen(
    child: IOSNativeTabBar._sheetSafeArea(
      super.buildPage(context, animation, secondaryAnimation),
    ),
  );
}

/// 用原生层转发的安全区覆盖 [MediaQuery] 的内边距
class NativeSafeArea extends StatelessWidget {
  const NativeSafeArea({
    super.key,
    required this.scale,
    this.overridePadding = true,
    required this.child,
  });

  final double scale;

  /// 为 false 时内边距保持外层给的值，组件结构不变
  final bool overridePadding;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    IOSNativeTabBar._syncTopBarRegionScale(scale);
    return ValueListenableBuilder<double>(
      valueListenable: IOSNativeTabBar.railContentMargin,
      builder: (context, contentMargin, child) => NativeBackScope(
        child: NativePageActionsScope(
          child: NativeVideoNavigationScope(
            child: ValueListenableBuilder<EdgeInsets?>(
              valueListenable: IOSNativeTabBar.safeArea,
              builder: (context, insets, child) {
                if (insets == null) return child!;
                return ValueListenableBuilder<bool>(
                  valueListenable: IOSNativeTabBar.playerFullScreen,
                  builder: (context, fullscreen, child) {
                    return ListenableBuilder(
                      listenable: Listenable.merge([
                        IOSNativeTabBar.enabledNotifier,
                        IOSNativeTabBar.rightRailDevice,
                        IOSNativeTabBar.innerPortrait,
                        IOSNativeTabBar.railSide,
                        IOSNativeTabBar.nativeTopTabBarTop,
                        IOSNativeTabBar.nativeTopChromeBottom,
                        IOSNativeTabBar.innerPortraitTopMetrics,
                      ]),
                      builder: (context, child) {
                        final rail = IOSNativeTabBar.rightRailDevice.value;
                        final innerPortrait =
                            IOSNativeTabBar.innerPortrait.value;
                        final metrics =
                            IOSNativeTabBar.innerPortraitTopMetrics.value;
                        final mediaQuery = MediaQuery.of(context);
                        var nativeInsets = insets;
                        final verticalRail =
                            rail &&
                            RailSpacing.sideFor(
                                  insets,
                                  reportedSide: IOSNativeTabBar.railSide.value,
                                ) !=
                                null;
                        if (rail) {
                          nativeInsets = RailSpacing.windowInsets(
                            insets,
                            fullScreen: fullscreen,
                            contentMargin: contentMargin,
                            reportedSide: IOSNativeTabBar.railSide.value,
                          );
                        }
                        final viewPadding = nativeInsets / scale;
                        return MediaQuery(
                          data: overridePadding
                              ? mediaQuery.copyWith(
                                  viewPadding: viewPadding,
                                  padding: viewPadding.copyWith(
                                    bottom: max(
                                      0,
                                      viewPadding.bottom -
                                          mediaQuery.viewInsets.bottom,
                                    ),
                                  ),
                                )
                              : mediaQuery,
                          child: RailViewportScope(
                            insets: rail ? viewPadding : EdgeInsets.zero,
                            systemInsets: insets / scale,
                            windowWidth: mediaQuery.size.width,
                            normalizedTop: verticalRail,
                            innerPortrait: innerPortrait,
                            topTabBarTop:
                                IOSNativeTabBar.nativeTopTabBarTop.value,
                            topChromeBottom:
                                IOSNativeTabBar.nativeTopChromeBottom.value,
                            innerPortraitRowY: metrics['rowY'],
                            innerPortraitStatusRightInset:
                                metrics['statusRightInset'],
                            innerPortraitDetailLeadingInset:
                                metrics['detailLeadingInset'],
                            innerPortraitDetailTrailingInset:
                                metrics['detailTrailingInset'],
                            child: child!,
                          ),
                        );
                      },
                      child: child,
                    );
                  },
                  child: child,
                );
              },
              child: child,
            ),
          ),
        ),
      ),
      child: child,
    );
  }
}

/// Retains a relocated control's original size, without paint, hits or semantics.
class NativeBackSlot extends StatelessWidget {
  const NativeBackSlot({super.key, required this.hidden, required this.child});
  final bool hidden;
  final Widget child;

  @override
  Widget build(BuildContext context) => Visibility(
    visible: !hidden,
    maintainSize: true,
    maintainAnimation: true,
    maintainState: true,
    child: child,
  );
}

/// Keeps page-local back controls in sync with the native button's actual visibility.
class NativeBackScope extends InheritedNotifier<ValueNotifier<bool>> {
  NativeBackScope({super.key, required super.child})
    : super(notifier: IOSNativeTabBar.backButtonVisible);

  static bool isVisible(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<NativeBackScope>()
          ?.notifier
          ?.value ??
      false;
}

class NativePageActionsScope extends InheritedNotifier<ValueNotifier<bool>> {
  NativePageActionsScope({super.key, required super.child})
    : super(notifier: IOSNativeTabBar.pageActionsVisible);

  static bool isVisible(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<NativePageActionsScope>()
          ?.notifier
          ?.value ??
      false;
}

class NativeVideoNavigationScope
    extends InheritedNotifier<ValueNotifier<bool>> {
  NativeVideoNavigationScope({super.key, required super.child})
    : super(notifier: IOSNativeTabBar.videoNavigationEnabled);

  static bool isEnabled(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<NativeVideoNavigationScope>()
          ?.notifier
          ?.value ??
      false;
}

class TopBarRegionScope
    extends InheritedNotifier<ValueNotifier<TopBarRegion?>> {
  TopBarRegionScope({super.key, required super.child})
    : super(notifier: IOSNativeTabBar.topBarRegion);
}

/// Top clearance reserved inside scrollables that scroll underneath a floating
/// native Liquid Glass top tab bar (Home & Dynamics on iPhone Duo).
class FloatingTopBarInset extends InheritedWidget {
  const FloatingTopBarInset({
    super.key,
    required this.top,
    required super.child,
  });

  final double top;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FloatingTopBarInset>()?.top ??
      0;

  @override
  bool updateShouldNotify(FloatingTopBarInset oldWidget) =>
      top != oldWidget.top;
}

/// Pure helper that maps a [TabController]'s continuous horizontal swipe
/// position to a target tab index with slight midpoint hysteresis (`±0.52`),
/// while ignoring intermediate indices during programmatic `animateTo` hops.
@visibleForTesting
int resolveSwipeSyncedTabIndex({
  required double animationValue,
  required int currentSynced,
  required int length,
  double hysteresisThreshold = 0.52,
}) {
  if (length <= 1) return 0;
  final clampedCurrent = currentSynced.clamp(0, length - 1);
  final clampedValue = animationValue.clamp(0.0, (length - 1).toDouble());
  final delta = clampedValue - clampedCurrent;
  if (delta >= hysteresisThreshold || delta <= -hysteresisThreshold) {
    return clampedValue.round().clamp(0, length - 1);
  }
  return clampedCurrent;
}

/// Synchronizes a Flutter [TabController] with the native Liquid Glass top
/// section bar in real time during interactive horizontal swipes, while
/// ignoring intermediate pages during programmatic multi-hop `animateTo` calls.
class NativeTopTabSync {
  NativeTopTabSync({
    required this.group,
    required this.controller,
    void Function(String group, int index)? onSelectSync,
    VoidCallback? onRevealBar,
  }) : _syncedIndex = controller.index,
       _onSelectSync =
           onSelectSync ??
           ((group, index) => IOSNativeTabBar.setTopTabSelected(
             group: group,
             selected: index,
           )),
       _onRevealBar =
           onRevealBar ??
           (() {
             if (IOSNativeTabBar.activeTopTabGroup == group) {
               IOSNativeTabBar.setTopTabBarCollapseProgress(0, animated: true);
             }
           }) {
    controller.addListener(_onTabChanged);
    controller.animation?.addListener(_onAnimationChanged);
  }

  final String group;
  final TabController controller;
  final void Function(String group, int index) _onSelectSync;
  final VoidCallback _onRevealBar;

  int _syncedIndex;
  bool _disposed = false;

  int get syncedIndex => _syncedIndex;

  void _emit(int target, {required bool reveal}) {
    if (_disposed || controller.length <= 0) return;
    final clamped = target.clamp(0, controller.length - 1);
    if (clamped == _syncedIndex) return;
    _syncedIndex = clamped;
    _onSelectSync(group, clamped);
    if (reveal) {
      _onRevealBar();
    }
  }

  void _onAnimationChanged() {
    if (_disposed || controller.indexIsChanging) return;
    final value = controller.animation?.value;
    if (value == null) return;
    final next = resolveSwipeSyncedTabIndex(
      animationValue: value,
      currentSynced: _syncedIndex,
      length: controller.length,
    );
    _emit(next, reveal: true);
  }

  void _onTabChanged() {
    if (_disposed) return;
    _emit(controller.index, reveal: true);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    controller.removeListener(_onTabChanged);
    controller.animation?.removeListener(_onAnimationChanged);
  }
}

/// Pure scroll-progress tracker that couples vertical list scrolling 1:1 to the
/// floating Liquid Glass top bar collapse progress (`0.0` visible → `1.0`
/// retracted) and snaps smoothly on release, matching iOS 26/27 bar
/// minimization physics.
@visibleForTesting
class NativeTopTabScrollTracker {
  NativeTopTabScrollTracker({
    required this.readProgress,
    required this.writeProgress,
  });

  final double Function() readProgress;
  final void Function(double progress, {required bool animated}) writeProgress;

  int _lastDirection =
      0; // +1 scrolling down (hiding), -1 scrolling up (showing)

  void handleUpdate({
    required double pixels,
    required double maxScrollExtent,
    required double scrollDelta,
    required double collapseExtent,
  }) {
    if (collapseExtent <= 0 || maxScrollExtent <= 0) {
      if (readProgress() != 0) {
        writeProgress(0, animated: false);
      }
      _lastDirection = 0;
      return;
    }

    if (pixels <= 0) {
      _lastDirection = -1;
      if (readProgress() != 0) {
        writeProgress(0, animated: false);
      }
      return;
    }

    // Ignore bottom rubber-band overscroll so bouncing at the end of a feed
    // never jitters the top bar.
    if (pixels >= maxScrollExtent) {
      return;
    }

    if (scrollDelta == 0) return;

    _lastDirection = scrollDelta > 0 ? 1 : -1;
    final current = readProgress();
    final next = (current + scrollDelta / collapseExtent).clamp(0.0, 1.0);
    // Near the very top of the feed, never retract further than the list has
    // actually scrolled down so pulling back to y=0 reaches 0.0 seamlessly.
    final maxAllowedAtTop = pixels < collapseExtent
        ? (pixels / collapseExtent).clamp(0.0, 1.0)
        : 1.0;
    final bounded = next > maxAllowedAtTop ? maxAllowedAtTop : next;
    writeProgress(bounded, animated: false);
  }

  void handleScrollEnd({
    required double pixels,
    required double collapseExtent,
  }) {
    final current = readProgress();
    if (pixels <= collapseExtent * 0.5) {
      _lastDirection = 0;
      if (current != 0) {
        writeProgress(0, animated: true);
      }
      return;
    }
    if (current <= 0 || current >= 1) {
      _lastDirection = 0;
      return;
    }
    final shouldCollapse = switch (_lastDirection) {
      > 0 => current >= 0.35,
      < 0 => current > 0.65,
      _ => current >= 0.5,
    };
    _lastDirection = 0;
    writeProgress(shouldCollapse ? 1.0 : 0.0, animated: true);
  }

  void reset() {
    _lastDirection = 0;
  }
}

/// Listens to vertical feed scrolls to continuously slide & scale the floating
/// native Liquid Glass top section bar 1:1 with scrolling, snapping cleanly on
/// release, bound live to [SettingBoxKey.hideTopBar].
class NativeTopTabBarScrollListener extends StatefulWidget {
  const NativeTopTabBarScrollListener({
    super.key,
    required this.enabled,
    required this.child,
  });

  final bool enabled;
  final Widget child;

  @override
  State<NativeTopTabBarScrollListener> createState() =>
      _NativeTopTabBarScrollListenerState();
}

class _NativeTopTabBarScrollListenerState
    extends State<NativeTopTabBarScrollListener> {
  late final NativeTopTabScrollTracker _tracker = NativeTopTabScrollTracker(
    readProgress: () => IOSNativeTabBar.topTabCollapseProgress,
    writeProgress: IOSNativeTabBar.setTopTabBarCollapseProgress,
  );

  bool _handleScroll(ScrollNotification notification) {
    if (!widget.enabled ||
        !IOSNativeTabBar.hideTopBar.value ||
        IOSNativeTabBar.isInnerPortraitMode(context)) {
      _tracker.reset();
      return false;
    }
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;
    final extent = IOSNativeTabBar.nativeTopTabBarCollapseExtent(context);

    if (notification is ScrollUpdateNotification) {
      _tracker.handleUpdate(
        pixels: metrics.pixels,
        maxScrollExtent: metrics.maxScrollExtent,
        scrollDelta: notification.scrollDelta ?? 0,
        collapseExtent: extent,
      );
      return false;
    }

    if (notification is ScrollEndNotification) {
      _tracker.handleScrollEnd(
        pixels: metrics.pixels,
        collapseExtent: extent,
      );
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return NotificationListener<ScrollNotification>(
      onNotification: _handleScroll,
      child: widget.child,
    );
  }
}

/// 状态栏那一行里能放顶栏的位置，见 [IOSNativeTabBar.topBarRegion]
@immutable
class TopBarRegion {
  const TopBarRegion({
    required this.height,
    required this.padding,
    required this.extent,
    required this.center,
    required this.minTop,
  });

  /// 状态栏那一行的高度（状态栏显示时的顶部安全区）
  final double height;

  /// 顶栏在这一行里的位置：上边距，以及左右避开圆角和状态栏的距离
  final EdgeInsets padding;

  /// 顶栏的高度
  final double extent;

  /// 系统让顶栏在这一行里垂直居中的中线位置（距屏幕顶边）
  final double center;

  /// 顶栏离屏幕顶边的最小距离
  final double minTop;

  /// 高度为 [barHeight] 的顶栏离屏幕顶边的距离，和系统放顶栏的方式一致：
  /// 以 [center] 居中，但不小于 [minTop]
  double topFor(double barHeight) => max(minTop, center - barHeight / 2);

  /// 原生层的值是原生 pt，按界面缩放换算成 Flutter 的逻辑像素，和
  /// [NativeSafeArea] 一样
  static TopBarRegion? fromMap(Object? value) {
    if (value is! Map) return null;
    final scale = Pref.uiScale;
    double get(String key) => ((value[key] as num?)?.toDouble() ?? 0) / scale;
    return TopBarRegion(
      height: get('height'),
      padding: EdgeInsets.only(
        top: get('top'),
        left: get('left'),
        right: get('right'),
      ),
      extent: get('extent'),
      center: get('center'),
      minTop: get('minTop'),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is TopBarRegion &&
      other.height == height &&
      other.padding == padding &&
      other.extent == extent &&
      other.center == center &&
      other.minTop == minTop;

  @override
  int get hashCode => Object.hash(height, padding, extent, center, minTop);
}

final class _NativeSearchBarEntry {
  _NativeSearchBarEntry({
    required this.owner,
    required this.route,
    required this.editable,
    required this.text,
    required this.hintText,
    required this.showUid,
    this.onChanged,
    this.onSubmitted,
    this.onCleared,
    this.onUidTap,
    this.onTap,
  });

  final int owner;
  final Route<dynamic> route;
  bool editable;
  String text;
  String hintText;
  bool showUid;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onCleared;
  final VoidCallback? onUidTap;
  final VoidCallback? onTap;
}
