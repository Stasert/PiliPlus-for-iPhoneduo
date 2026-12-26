import Flutter
import UIKit
import Symbols
import SwiftUI

/// Physical side of the window's system bar, independent of language direction.
enum DuoRailSide: String {
  case left, right

  @available(iOS 26.0, *)
  static func resolve(in view: UIView) -> DuoRailSide? {
    #if compiler(>=6.4)
      if #available(iOS 27.1, *) {
        let rtl = view.effectiveUserInterfaceLayoutDirection == .rightToLeft
        switch view.traitCollection.verticalBarEdge {
        case .leading: return rtl ? .right : .left
        case .trailing: return rtl ? .left : .right
        default: return nil
        }
      }
    #endif
    return nil
  }
}

struct DuoRailPlacement {
  // R20's normal right-hand command origin, in UIKit points. A fresh left
  // window has no previous trailing anchor; retain the same normal height.
  static let normalCommandTop: CGFloat = 176

  static func centerX(bounds: CGRect, side: DuoRailSide, railWidth: CGFloat,
    anchor: CGRect) -> CGFloat {
    let margin = max(48, railWidth / 2)
    let fallback = side == .left ? bounds.minX + margin : bounds.maxX - margin
    // A trait update can precede UIKit's anchor relocation. Never reuse an
    // anchor from the opposite edge during a live window move/resize.
    let valid = side == .left
      ? anchor.midX >= bounds.minX + 22 && anchor.midX <= bounds.minX + max(72, railWidth)
      : anchor.midX <= bounds.maxX - 22 && anchor.midX >= bounds.maxX - max(72, railWidth)
    return valid && anchor.midX.isFinite ? anchor.midX : fallback
  }

  static func videoFrame(in bounds: CGRect, from frame: [String: Double]?) -> CGRect? {
    guard let frame, !bounds.isEmpty,
      let bottom = frame["bottom"], let right = frame["right"],
      bottom.isFinite, right.isFinite, bottom > 0, bottom <= 1.001 else { return nil }
    let left = frame["left"] ?? 0
    guard left.isFinite, left >= 0, right > left, right <= 1.001 else { return nil }
    if let aspect = frame["aspect"],
      !aspect.isFinite || abs(aspect - bounds.width / max(1, bounds.height)) > 0.03 { return nil }
    return CGRect(x: bounds.minX + left * bounds.width, y: bounds.minY,
      width: (right - left) * bounds.width, height: bottom * bounds.height)
  }

  static func overlapsRail(_ player: CGRect, in bounds: CGRect, side: DuoRailSide,
    railWidth: CGFloat) -> Bool {
    side == .left ? player.minX < bounds.minX + railWidth : player.maxX > bounds.maxX - railWidth
  }

  /// Avoid the actual player on either window edge, including a narrow
  /// inner-display split. Physical screen size does not describe this overlap.
  static func videoDockTop(bounds: CGRect, side: DuoRailSide, railWidth: CGFloat,
    anchorTop: CGFloat, frame: [String: Double]?, enabled: Bool) -> CGFloat {
    guard enabled, let player = videoFrame(in: bounds, from: frame),
      overlapsRail(player, in: bounds, side: side, railWidth: railWidth) else { return anchorTop }
    return max(anchorTop, player.maxY + 8)
  }

  static func commandTop(side: DuoRailSide, anchorTop: CGFloat,
    trailingReference: CGFloat?) -> CGFloat {
    side == .left ? max(anchorTop, max(normalCommandTop, trailingReference ?? normalCommandTop)) : anchorTop
  }
}

struct PersistedSurfaceAppearance {
  let colorARGB: Int
  let dark: Bool
  let followSystem: Bool
  let accentARGB: Int?
  let onAccentARGB: Int?

  private static let colorKey = "piliplus.surfaceAppearance.color"
  private static let darkKey = "piliplus.surfaceAppearance.dark"
  private static let followSystemKey = "piliplus.surfaceAppearance.followSystem"
  private static let accentKey = "piliplus.surfaceAppearance.accent"
  private static let onAccentKey = "piliplus.surfaceAppearance.onAccent"

  static func load() -> PersistedSurfaceAppearance? {
    let defaults = UserDefaults.standard
    guard let color = defaults.object(forKey: colorKey) as? Int else { return nil }
    let dark = defaults.bool(forKey: darkKey)
    let followSystem = defaults.object(forKey: followSystemKey) as? Bool ?? true
    let accent = defaults.object(forKey: accentKey) as? Int
    let onAccent = defaults.object(forKey: onAccentKey) as? Int
    return PersistedSurfaceAppearance(
      colorARGB: color,
      dark: dark,
      followSystem: followSystem,
      accentARGB: accent,
      onAccentARGB: onAccent)
  }

  static func save(colorARGB: Int, dark: Bool, followSystem: Bool, accentARGB: Int?, onAccentARGB: Int?) {
    let defaults = UserDefaults.standard
    defaults.set(colorARGB, forKey: colorKey)
    defaults.set(dark, forKey: darkKey)
    defaults.set(followSystem, forKey: followSystemKey)
    if let accentARGB { defaults.set(accentARGB, forKey: accentKey) }
    if let onAccentARGB { defaults.set(onAccentARGB, forKey: onAccentKey) }
  }

  static func saveFollowSystem(_ followSystem: Bool) {
    UserDefaults.standard.set(followSystem, forKey: followSystemKey)
  }

  static func color(fromARGB argb: Int) -> UIColor {
    UIColor(
      red: CGFloat((argb >> 16) & 255) / 255,
      green: CGFloat((argb >> 8) & 255) / 255,
      blue: CGFloat(argb & 255) / 255,
      alpha: CGFloat((argb >> 24) & 255) / 255)
  }

  func resolvedSurfaceColor(systemStyle: UIUserInterfaceStyle) -> UIColor {
    if followSystem {
      let systemDark = systemStyle == .dark
      return dark == systemDark ? Self.color(fromARGB: colorARGB) : .systemBackground
    }
    return Self.color(fromARGB: colorARGB)
  }

  var overrideStyle: UIUserInterfaceStyle {
    followSystem ? .unspecified : (dark ? .dark : .light)
  }
}

class SceneDelegate: FlutterSceneDelegate {
  private var windowTraitRegistration: Any?

  @available(iOS 26.0, *)
  override func preferredWindowingControlStyle(
    for windowScene: UIWindowScene
  ) -> UIWindowScene.WindowingControlStyle {
    return .minimal
  }

  override func scene(
    _ scene: UIScene,
    willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions
  ) {
    // FlutterSceneDelegate declares this method but may not implement it.
    if FlutterSceneDelegate.instancesRespond(
      to: #selector(UISceneDelegate.scene(_:willConnectTo:options:)))
    {
      super.scene(scene, willConnectTo: session, options: connectionOptions)
    }
    // iPhone on iOS 26+: host Flutter in a native tab bar controller so the
    // main navigation uses the system Liquid Glass tab bar, which iPhone Duo
    // also places in its vertical status bar.
    if #available(iOS 26.0, *), UIDevice.current.userInterfaceIdiom == .phone,
      let window,
      let flutterViewController = window.rootViewController as? FlutterViewController
    {
      let savedAppearance = PersistedSurfaceAppearance.load()
      let systemStyle = window.traitCollection.userInterfaceStyle
      let initialColor = savedAppearance?.resolvedSurfaceColor(systemStyle: systemStyle) ?? .systemBackground
      let initialStyle = savedAppearance?.overrideStyle ?? .unspecified
      window.backgroundColor = initialColor

      let tabs = NativeTabBarController(
        flutterViewController: flutterViewController,
        initialAppearance: savedAppearance,
        initialColor: initialColor)
      let navigation = NativePageNavigationController(rootViewController: tabs)
      navigation.overrideUserInterfaceStyle = initialStyle
      navigation.view.backgroundColor = initialColor
      if let savedAppearance {
        let initialDark = savedAppearance.followSystem ? (systemStyle == .dark) : savedAppearance.dark
        if let accentARGB = savedAppearance.accentARGB {
          let accent = PersistedSurfaceAppearance.color(fromARGB: accentARGB)
          let onAccent = savedAppearance.onAccentARGB.map(PersistedSurfaceAppearance.color(fromARGB:)) ?? .white
          navigation.setAccentAppearance(accent: accent, onAccent: onAccent, dark: initialDark)
        } else {
          navigation.setAppearanceDark(initialDark)
        }
      }
      navigation.onInteractionBlockChanged = { [weak tabs] blocked in
        tabs?.setInteractionBlocked(blocked)
      }
      navigation.onHome = { [weak tabs] completion in tabs?.requestHome(completion: completion) }
      navigation.onBack = { [weak tabs] completion in
        tabs?.requestBack(completion: completion)
      }
      navigation.onPageAction = { [weak tabs] owner, id, completion in
        tabs?.requestPageAction(owner: owner, id: id, completion: completion)
      }
      navigation.onCommentAction = { [weak tabs] owner, completion in
        tabs?.requestCommentAction(owner: owner, completion: completion)
      }
      navigation.onCommentVisibilityChange = { [weak tabs] owner, visible in
        tabs?.publishCommentVisibility(owner: owner, visible: visible)
      }
      navigation.onVisibilityChange = { [weak tabs] back, actions, video, home in
        tabs?.publishBarVisibility(back: back, actions: actions, video: video, home: home)
      }
      navigation.onTopTabSelected = { [weak tabs] group, index in
        tabs?.notifyTopTabSelected(group: group, index: index)
      }
      navigation.onTopTabReselected = { [weak tabs] group, index in
        tabs?.notifyTopTabReselected(group: group, index: index)
      }
      navigation.onTopTabBarTopChange = { [weak tabs] top in
        tabs?.notifyTopTabBarTop(top)
      }
      navigation.onTopChromeBottomChange = { [weak tabs] bottom in
        tabs?.notifyTopChromeBottom(bottom)
      }
      navigation.onInnerPortraitTopMetricsChange = { [weak tabs] metrics in
        tabs?.notifyInnerPortraitTopMetrics(metrics)
      }
      navigation.onSearchTextChanged = { [weak tabs] owner, text in
        tabs?.notifySearchTextChanged(owner: owner, text: text)
      }
      navigation.onSearchSubmitted = { [weak tabs] owner, text in
        tabs?.notifySearchSubmitted(owner: owner, text: text)
      }
      navigation.onSearchCleared = { [weak tabs] owner in
        tabs?.notifySearchCleared(owner: owner)
      }
      navigation.onSearchUidTapped = { [weak tabs] owner in
        tabs?.notifySearchUidTapped(owner: owner)
      }
      navigation.onSearchBarTapped = { [weak tabs] owner in
        tabs?.notifySearchBarTapped(owner: owner)
      }
      navigation.onSearchBarBottomChange = { [weak tabs] bottom in
        tabs?.notifySearchBarBottom(bottom)
      }
      windowTraitRegistration = window.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak tabs] (window: UIWindow, _) in
        tabs?.systemInterfaceStyleDidChange(window.traitCollection.userInterfaceStyle)
      }
      window.rootViewController = navigation
    }
  }
}

/// Hosts the single Flutter view inside whichever tab is selected. Dart sends
/// the tabs over `piliplus/native_tab_bar`; until then the tab bar is hidden
/// and Flutter draws its own navigation.
@available(iOS 26.0, *)
final class NativeTabBarController: UITabBarController, UITabBarControllerDelegate {
  private let flutterViewController: FlutterViewController
  private var channel: FlutterMethodChannel?

  init(
    flutterViewController: FlutterViewController,
    initialAppearance: PersistedSurfaceAppearance? = nil,
    initialColor: UIColor? = nil
  ) {
    self.flutterViewController = flutterViewController
    super.init(nibName: nil, bundle: nil)
    if let initialAppearance {
      followSystemAppearance = initialAppearance.followSystem
      surfaceDarkAppearance = initialAppearance.dark
    }
    surfaceColor = initialColor
    let initialStyle = initialAppearance?.overrideStyle ?? .unspecified
    overrideUserInterfaceStyle = initialStyle
    flutterViewController.overrideUserInterfaceStyle = initialStyle
    if let initialColor {
      view.backgroundColor = initialColor
      flutterViewController.view.backgroundColor = initialColor
    }
    if let accentARGB = initialAppearance?.accentARGB {
      let accent = PersistedSurfaceAppearance.color(fromARGB: accentARGB)
      tabBar.tintColor = accent
      view.tintColor = accent
    }
    delegate = self
    let channel = FlutterMethodChannel(
      name: "piliplus/native_tab_bar",
      binaryMessenger: flutterViewController.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call, result: result)
    }
    self.channel = channel
    let host = makeHost()
    viewControllers = [host]
    host.embed(flutterViewController)
    setTabBarHidden(true, animated: false)
  }

  private var safeArea = UIEdgeInsets.zero
  private var reportedRailSide: DuoRailSide?
  private var layoutRailSide: DuoRailSide?
  private var canGoBack = false
  private var isPlayerFullScreen = false
  private var isLiveFullScreen = false
  private var tabsConfigured = false
  private var requestedTabBarHidden = true
  private var appliedTabBarHidden = true
  private var videoChrome: [String: Any]?
  private var interactionBlocked = false
  func setInteractionBlocked(_ blocked: Bool) {
    interactionBlocked = blocked
    updateTabBarVisibility(animated: false)
  }
  var isInnerDisplay: Bool {
    guard let screen = view.window?.windowScene?.screen else { return false }
    return min(screen.bounds.width, screen.bounds.height) >= 600
  }
  var isInnerPortrait: Bool {
    isInnerDisplay && !hasVerticalBar && view.bounds.height > view.bounds.width
  }
  private var reportedInnerPortrait: Bool?
  private var navigationHost: NativePageNavigationController? {
    navigationController as? NativePageNavigationController
  }

  private func updateBackButton() {
    navigationHost?.setPageState(canGoBack: canGoBack,
      fullScreen: isPlayerFullScreen || isLiveFullScreen)
  }

  private var railTransition: DuoRailTransition?
  private var lastRailTransitionID = 0
  private weak var flutterSurface: DuoFlutterSurfaceView?

  func setFlutterSurface(_ surface: DuoFlutterSurfaceView?) {
    let opaque = !hasVerticalBar
    if flutterViewController.isViewOpaque != opaque { flutterViewController.isViewOpaque = opaque }
    // Changing the controller flag after its view loads does not reliably
    // clear FlutterView/CAMetalLayer opacity. Keep all three in agreement.
    if flutterViewController.view.isOpaque != opaque { flutterViewController.view.isOpaque = opaque }
    if flutterViewController.view.layer.isOpaque != opaque { flutterViewController.view.layer.isOpaque = opaque }
    guard flutterSurface !== surface else { return }
    flutterSurface = surface
    flutterViewController.view.backgroundColor = opaque ? (surfaceColor ?? .systemBackground) : .clear
    for host in viewControllers?.compactMap({ $0 as? FlutterHostViewController }) ?? [] {
      host.setFlutterSurface(surface)
    }
    updateTabBarVisibility(animated: false)
    channel?.invokeMethod("pageSurfaceRaised", arguments: surface != nil)
  }

  private func updateTabBarVisibility(animated: Bool) {
    let fullScreen = isPlayerFullScreen || isLiveFullScreen || (videoChrome?["fullScreen"] as? Bool ?? false)
    // On Duo the actual page surface lives above UITabBar. Secondary pages
    // cover the still-mounted system tabs with their own opaque background.
    let hidden = !tabsConfigured || fullScreen
      || (!hasVerticalBar && (canGoBack || requestedTabBarHidden || interactionBlocked))
    if hidden != appliedTabBarHidden || isTabBarHidden != hidden {
      appliedTabBarHidden = hidden
      setTabBarHidden(hidden, animated: hasVerticalBar ? false : animated)
    }
    let interactive = !canGoBack && !interactionBlocked && railTransition == nil && !fullScreen
    let side = DuoRailSide.resolve(in: view) ?? .right
    let inset = side == .left ? max(safeArea.left, view.safeAreaInsets.left) : max(safeArea.right, view.safeAreaInsets.right)
    flutterSurface?.railSide = side
    flutterSurface?.railWidth = hasVerticalBar ? max(72, inset) : 0
    flutterSurface?.passesRootRailTouches = hasVerticalBar && interactive
  }

  func requestHome(completion: @escaping () -> Void) {
    channel?.invokeMethod("home", arguments: nil) { _ in completion() }
  }

  func requestBack(completion: @escaping () -> Void) {
    channel?.invokeMethod("back", arguments: nil) { _ in completion() }
  }

  func requestPageAction(owner: Int, id: String, completion: @escaping () -> Void) {
    channel?.invokeMethod("pageAction", arguments: ["owner": owner, "id": id]) {
      _ in completion()
    }
  }

  func requestCommentAction(owner: Int, completion: @escaping () -> Void) {
    channel?.invokeMethod("commentAction", arguments: owner) { _ in completion() }
  }

  func publishCommentVisibility(owner: Int, visible: Bool) {
    channel?.invokeMethod("commentButtonVisible", arguments: ["owner": owner, "visible": visible])
  }

  func publishBarVisibility(back: Bool, actions: Bool, video: Bool, home: Bool) {
    channel?.invokeMethod("homeToolsVisible", arguments: home)
    channel?.invokeMethod("backButtonVisible", arguments: back)
    channel?.invokeMethod("pageActionsVisible", arguments: actions)
    channel?.invokeMethod("videoNavigationEnabled", arguments: video)
  }

  func notifyTopTabSelected(group: String, index: Int) {
    channel?.invokeMethod("topTabSelected", arguments: ["group": group, "index": index])
  }

  func notifyTopTabReselected(group: String, index: Int) {
    channel?.invokeMethod("topTabReselected", arguments: ["group": group, "index": index])
  }

  private var reportedTopTabBarTop: CGFloat?
  func notifyTopTabBarTop(_ top: CGFloat) {
    guard reportedTopTabBarTop != top else { return }
    reportedTopTabBarTop = top
    channel?.invokeMethod("topTabBarTop", arguments: Double(top))
  }

  private var reportedTopChromeBottom: CGFloat?
  func notifyTopChromeBottom(_ bottom: CGFloat) {
    guard reportedTopChromeBottom == nil || abs(reportedTopChromeBottom! - bottom) > 0.5 else { return }
    reportedTopChromeBottom = bottom
    channel?.invokeMethod("topChromeBottom", arguments: Double(bottom))
  }

  private var reportedInnerPortraitMetrics: [String: Double]?
  func notifyInnerPortraitTopMetrics(_ metrics: [String: Double]) {
    if let prev = reportedInnerPortraitMetrics, prev.count == metrics.count,
      metrics.allSatisfy({ abs((prev[$0.key] ?? -.infinity) - $0.value) <= 0.5 }) {
      return
    }
    reportedInnerPortraitMetrics = metrics
    channel?.invokeMethod("innerPortraitTopMetrics", arguments: metrics)
  }

  func notifySearchTextChanged(owner: Int, text: String) {
    channel?.invokeMethod("searchTextChanged", arguments: ["owner": owner, "text": text])
  }

  func notifySearchSubmitted(owner: Int, text: String) {
    channel?.invokeMethod("searchSubmitted", arguments: ["owner": owner, "text": text])
  }

  func notifySearchCleared(owner: Int) {
    channel?.invokeMethod("searchCleared", arguments: owner)
  }

  func notifySearchUidTapped(owner: Int) {
    channel?.invokeMethod("searchUidTapped", arguments: owner)
  }

  func notifySearchBarTapped(owner: Int) {
    channel?.invokeMethod("searchBarTapped", arguments: owner)
  }

  private var reportedSearchBarBottom: CGFloat?
  func notifySearchBarBottom(_ bottom: CGFloat) {
    guard reportedSearchBarBottom == nil || abs(reportedSearchBarBottom! - bottom) > 0.5 else { return }
    reportedSearchBarBottom = bottom
    channel?.invokeMethod("searchBarBottom", arguments: Double(bottom))
  }

  private func makeHost() -> FlutterHostViewController {
    let host = FlutterHostViewController()
    if let color = surfaceColor {
      host.view.backgroundColor = color
    }
    host.setFlutterSurface(flutterSurface)
    host.onSafeAreaChange = { [weak self, weak host] insets in
      guard let self, let host else { return }
      self.safeAreaHost = host
      self.publishSafeArea(insets, of: host)
    }
    host.onLayout = { [weak self, weak host] in
      guard let self, let view = host?.view else { return }
      self.updateTopBarRegion(view)
    }
    return host
  }

  /// The host that last reported its safe area, to send it again after the
  /// home page shows the status bar (see [mainHidesStatusBar]).
  private weak var safeAreaHost: FlutterHostViewController?

  private func publishSafeArea(_ insets: UIEdgeInsets, of host: FlutterHostViewController) {
    // A host outside the window (a tab that is not shown yet, when embed()
    // moves Flutter into it) reports all zeros, and Dart would lay out one
    // frame without the safe area. The real insets follow once the host is
    // in the window (viewIsAppearing / viewSafeAreaInsetsDidChange).
    guard let window = host.view.window else { return }
    var insets = insets
    // iPhone Duo: UIKit moves the navigation bar into the vertical bar but
    // still adds its height to the top safe area. Nothing is drawn there, so
    // keep the window's own top inset and the page does not move down.
    insets.top = min(insets.top, window.safeAreaInsets.top)
    // iPhone Duo: while the status bar sits in the vertical bar on the side,
    // nothing is shown at the top edge, but a real device can still report a
    // top inset (about 20pt; the simulator reports 0), which left an empty
    // strip above every page. Normal iPhones in landscape have at most about
    // 62pt on the Dynamic Island side, so 72 only matches the vertical bar.
    if max(insets.left, insets.right) >= 72 {
      insets.top = 0
    }
    // iPhone Duo unfolded in portrait: the home page hides the status bar
    // while its top bar is scrolled away, and draws its own row where the
    // status bar was. The top inset dropping to 0 in the middle of the drag
    // would make Flutter lay out the whole app again and the bar stutter,
    // so keep the inset from before; it is sent again once the status bar
    // is shown (see mainHidesStatusBar).
    if mainHidesStatusBar || isInnerPortraitVideoStatusBarHidden {
      insets.top = safeArea.top
    }
    let side = DuoRailSide.resolve(in: view)
    guard insets != self.safeArea || side != reportedRailSide else { return }
    self.safeArea = insets
    reportedRailSide = side
    self.updateBackButton()
    self.channel?.invokeMethod("safeArea", arguments: Self.encode(insets, side: side))
  }

  // iPhone Duo unfolded in portrait: the status bar sits only in the top-right
  // corner, and the system reserves just that corner. The home page puts its
  // own row of buttons in the rest of the status bar row, at the place UIKit
  // gives for a top bar, so nothing is hard-coded to a particular device.
  private static let topBarExtent: CGFloat = 44
  private var topBarRegion: [String: Double]?

  private func updateTopBarRegion(_ view: UIView) {
    #if compiler(>=6.4)
      if #available(iOS 27.1, *) {
        guard let window = view.window else { return }
        // Pages hide the status bar (the video page, the home page while its
        // top bar is scrolled away); then the corner is not reserved. Keep the
        // values from when it was shown so the layout does not jump.
        if window.windowScene?.statusBarManager?.isStatusBarHidden ?? false { return }
        var region: [String: Double]?
        let width = view.bounds.width
        let topCorner = view.reservedRegions(kind: .occlusion).contains {
          $0.frame.minY <= 0 && $0.frame.height > 0 && $0.frame.width < width / 2
        }
        if traitCollection.verticalBarEdge == .unspecified && topCorner {
          let bar = view.edgeInsets(for: .bar(onEdge: UIRectEdge.top, extent: Self.topBarExtent))
          // UIKit centers a top bar in the status bar row but keeps it at
          // least some distance from the top edge; a tall bar shows that
          // distance. Dart places bars of other heights (an app bar is 56)
          // the same way.
          let tall = view.edgeInsets(for: .bar(onEdge: UIRectEdge.top, extent: 64))
          region = [
            "height": min(view.safeAreaInsets.top, window.safeAreaInsets.top),
            "top": bar.top, "left": bar.left, "right": bar.right,
            "extent": Self.topBarExtent,
            "center": bar.top + Self.topBarExtent / 2,
            "minTop": tall.top,
          ]
        }
        guard region != topBarRegion else { return }
        topBarRegion = region
        channel?.invokeMethod("topBarRegion", arguments: region)
      }
    #endif
  }

  private static func encode(_ insets: UIEdgeInsets, side: DuoRailSide?) -> [String: Any] {
    [
      "top": insets.top, "left": insets.left,
      "bottom": insets.bottom, "right": insets.right,
      "railSide": side?.rawValue ?? "none",
    ]
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  private func applyNavigationState(_ state: [String: Any]) {
    if let tab = state["topTabBar"] as? [String: Any] {
      navigationHost?.setTopTabBar(
        visible: tab["visible"] as? Bool ?? false,
        group: tab["group"] as? String ?? "",
        titles: tab["titles"] as? [String] ?? [],
        selected: tab["selected"] as? Int ?? 0,
        leadingInset: CGFloat(tab["leadingInset"] as? Double ?? 0),
        trailingInset: CGFloat(tab["trailingInset"] as? Double ?? 0))
    }
    if let page = state["page"] as? [String: Any] {
      videoChrome = page["video"] as? [String: Any]
      if videoChrome == nil && isPlayerFullScreen { isPlayerFullScreen = false; updateBackButton() }
      canGoBack = page["canGoBack"] as? Bool ?? canGoBack
      navigationHost?.setPageActions(owner: page["owner"] as? Int ?? 0,
        items: page["items"] as? [[String: Any]] ?? [], video: videoChrome,
        homeTools: page["homeTools"] as? Bool ?? false, canGoBack: canGoBack, backOnly: page["backOnly"] as? Bool ?? true)
    }
    if let presentation = state["presentation"] as? [String: Any] {
      navigationHost?.setModalOverlayVisible(presentation["modal"] as? Bool ?? false)
    }
    if let comment = state["comment"] as? [String: Any] {
      navigationHost?.setCommentAction(owner: comment["owner"] as? Int ?? 0,
        visible: comment["visible"] as? Bool ?? false,
        label: comment["label"] as? String ?? "发表评论")
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "setSurfaceAppearance":
      if let args = call.arguments as? [String: Any], let argb = args["color"] as? Int {
        let color = PersistedSurfaceAppearance.color(fromARGB: argb)
        let dark = args["dark"] as? Bool ?? false
        let followSystem = args["followSystem"] as? Bool ?? followSystemAppearance
        let accentArgb = args["accent"] as? Int
        let onAccentArgb = args["onAccent"] as? Int
        surfaceDarkAppearance = dark
        followSystemAppearance = followSystem
        surfaceColor = color
        PersistedSurfaceAppearance.save(
          colorARGB: argb,
          dark: dark,
          followSystem: followSystem,
          accentARGB: accentArgb,
          onAccentARGB: onAccentArgb)
        applySurfaceAppearanceStyle()
        view.window?.backgroundColor = color
        view.backgroundColor = color
        navigationHost?.view.backgroundColor = color
        for host in viewControllers?.compactMap({ $0 as? FlutterHostViewController }) ?? [] {
          host.view.backgroundColor = color
        }
        if !hasVerticalBar {
          flutterViewController.view.backgroundColor = color
        }
        if let accentArgb {
          let accent = PersistedSurfaceAppearance.color(fromARGB: accentArgb)
          let onAccent = onAccentArgb.map(PersistedSurfaceAppearance.color(fromARGB:)) ?? .white
          tabBar.tintColor = accent
          view.tintColor = accent
          navigationHost?.setAccentAppearance(accent: accent, onAccent: onAccent, dark: dark)
        } else {
          navigationHost?.setAppearanceDark(dark)
        }
      }
      result(nil)
    case "setFollowSystemAppearance":
      let follow = call.arguments as? Bool ?? true
      followSystemAppearance = follow
      PersistedSurfaceAppearance.saveFollowSystem(follow)
      if applySurfaceAppearanceStyle() {
        applyStatusBarAppearanceUpdate(animated: false)
      }
      result(nil)
    case "setRailTransition":
      if let state = DuoRailTransition(call.arguments) {
        if state.id >= lastRailTransitionID {
          lastRailTransitionID = state.id
          railTransition = state.active ? state : nil
          navigationHost?.performNavigationUpdates {
            if let arguments = call.arguments as? [String: Any],
              let initial = arguments["navigation"] as? [String: Any] {
              applyNavigationState(initial)
            }
            navigationHost?.setRailTransition(state)
          }
          updateTabBarVisibility(animated: false)
          if let arguments = call.arguments as? [String: Any], arguments["navigation"] != nil {
            verticalBarDidChange()
          }
        }
      }
      result(nil)
    case "setNavigationState":
      let state = call.arguments as? [String: Any] ?? [:]
      navigationHost?.performNavigationUpdates { applyNavigationState(state) }
      verticalBarDidChange()
      result(nil)
    case "setCommentAction":
      let args = call.arguments as? [String: Any] ?? [:]
      navigationHost?.setCommentAction(owner: args["owner"] as? Int ?? 0,
        visible: args["visible"] as? Bool ?? false, label: args["label"] as? String ?? "发表评论")
      result(nil)
    case "setSearchBar":
      let args = call.arguments as? [String: Any] ?? [:]
      navigationHost?.setSearchBar(
        visible: args["visible"] as? Bool ?? false,
        owner: args["owner"] as? Int ?? 0,
        editable: args["editable"] as? Bool ?? true,
        text: args["text"] as? String ?? "",
        hint: args["hint"] as? String ?? "搜索",
        showUid: args["showUid"] as? Bool ?? false,
        focusRequest: args["focusRequest"] as? Bool ?? false,
        resignRequest: args["resignRequest"] as? Bool ?? false)
      result(nil)
    case "setPageActions":
      if let args = call.arguments as? [String: Any] {
        videoChrome = args["video"] as? [String: Any]
        canGoBack = args["canGoBack"] as? Bool ?? canGoBack
        navigationHost?.setPageActions(
          owner: args["owner"] as? Int ?? 0,
          items: args["items"] as? [[String: Any]] ?? [], video: videoChrome,
          homeTools: args["homeTools"] as? Bool ?? false, canGoBack: canGoBack, backOnly: args["backOnly"] as? Bool ?? true)
        verticalBarDidChange()
      }
      result(nil)
    case "setCanGoBack":
      canGoBack = call.arguments as? Bool ?? false
      updateBackButton()
      updateTabBarVisibility(animated: true)
      result(nil)
    case "setFullScreen":
      isPlayerFullScreen = call.arguments as? Bool ?? false
      updateBackButton()
      verticalBarDidChange(forceStatusUpdate: true)
      result(nil)
    case "setLiveFullScreen":
      isLiveFullScreen = call.arguments as? Bool ?? false
      updateBackButton()
      verticalBarDidChange(forceStatusUpdate: true)
      result(nil)
    case "getNavigationCapabilities":
      if let bottom = reportedSearchBarBottom {
        channel?.invokeMethod("searchBarBottom", arguments: Double(bottom))
      }
      if let bottom = reportedTopChromeBottom {
        channel?.invokeMethod("topChromeBottom", arguments: Double(bottom))
      }
      if let top = reportedTopTabBarTop {
        channel?.invokeMethod("topTabBarTop", arguments: Double(top))
      }
      result([
        "verticalRail": hasVerticalBar,
        "innerPortrait": isInnerPortrait,
        "commentActions": true,
      ])
    case "getSafeArea":
      result(Self.encode(safeArea, side: DuoRailSide.resolve(in: view)))
    case "getTopBarRegion":
      result(topBarRegion)
    case "setMainHidesStatusBar":
      mainHidesStatusBar = call.arguments as? Bool ?? false
      result(nil)
    case "setTabs":
      guard let args = call.arguments as? [String: Any],
        let tabs = args["tabs"] as? [[String: String]], tabs.count > 1
      else { return result(false) }
      let selected = min(args["selected"] as? Int ?? 0, tabs.count - 1)
      let hosts = tabs.map { tab -> FlutterHostViewController in
        let host = makeHost()
        let symbols = Self.symbols(for: tab["id"] ?? "")
        host.tabBarItem = UITabBarItem(
          title: tab["title"],
          image: UIImage(systemName: symbols.normal),
          selectedImage: UIImage(systemName: symbols.selected))
        return host
      }
      hosts[selected].embed(flutterViewController)
      viewControllers = hosts
      selectedIndex = selected
      tabsConfigured = true
      requestedTabBarHidden = false
      updateTabBarVisibility(animated: false)
      result(true)
    case "setSelected":
      if let index = call.arguments as? Int { select(index) }
      result(nil)
    case "setBadge":
      if let args = call.arguments as? [String: Any], let index = args["index"] as? Int,
        let item = viewControllers?[safe: index]?.tabBarItem
      {
        item.badgeValue = args["value"] as? String

      }
      result(nil)
    case "setTopTabBar":
      if let args = call.arguments as? [String: Any] {
        navigationHost?.setTopTabBar(
          visible: args["visible"] as? Bool ?? false,
          group: args["group"] as? String ?? "",
          titles: args["titles"] as? [String] ?? [],
          selected: args["selected"] as? Int ?? 0,
          leadingInset: CGFloat(args["leadingInset"] as? Double ?? 0),
          trailingInset: CGFloat(args["trailingInset"] as? Double ?? 0))
      }
      result(nil)
    case "setTopTabSelected":
      if let args = call.arguments as? [String: Any] {
        navigationHost?.setTopTabSelected(
          group: args["group"] as? String ?? "",
          selected: args["selected"] as? Int ?? 0)
      }
      result(nil)
    case "setTopTabBarCollapse":
      if let args = call.arguments as? [String: Any] {
        navigationHost?.setTopTabBarCollapseProgress(
          CGFloat(args["progress"] as? Double ?? 0),
          animated: args["animated"] as? Bool ?? false)
      }
      result(nil)
    case "setTopTabBarCollapsed":
      let collapsed = call.arguments as? Bool ?? false
      navigationHost?.setTopTabBarCollapseProgress(collapsed ? 1 : 0, animated: true)
      result(nil)
    case "setHidden":
      requestedTabBarHidden = call.arguments as? Bool ?? false
      updateTabBarVisibility(animated: true)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private static func symbols(for id: String) -> (normal: String, selected: String) {
    switch id {
    case "home": return ("house", "house.fill")
    case "dynamics": return ("circle.dashed", "circle.dashed.inset.filled")
    case "mine": return ("person", "person.fill")
    default: return ("circle", "circle.fill")
    }
  }

  private func select(_ index: Int) {
    guard let host = viewControllers?[safe: index] as? FlutterHostViewController,
      index != selectedIndex
    else { return }
    host.embed(flutterViewController)
    selectedIndex = index
  }

  func tabBarController(
    _ tabBarController: UITabBarController, shouldSelect viewController: UIViewController
  ) -> Bool {
    guard !canGoBack, !interactionBlocked, railTransition == nil else { return false }
    if viewController === selectedViewController {
      channel?.invokeMethod("select", arguments: selectedIndex)
      return false
    }
    // Move the Flutter view into the tab before UIKit shows it.
    (viewController as? FlutterHostViewController)?.embed(flutterViewController)
    return true
  }

  func tabBarController(
    _ tabBarController: UITabBarController, didSelect viewController: UIViewController
  ) {
    channel?.invokeMethod("select", arguments: selectedIndex)
  }

  override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
    flutterViewController.supportedInterfaceOrientations
  }

  // Normal Duo pages retain the system rail. Only fullscreen hides it; video
  // pixels can extend underneath without changing the rest of the page's inset.
  private var hasVerticalBar = false {
    didSet { verticalBarDidChange() }
  }
  private var isVerticalBarHidden: Bool {
    guard hasVerticalBar else { return false }
    return DuoStatusBarPolicy.hidesStatusIcons(
      inner: isInnerDisplay, side: DuoRailSide.resolve(in: view),
      windowSize: view.window?.bounds.size ?? .zero,
      screenSize: view.window?.windowScene?.screen.bounds.size ?? .zero,
      playerFullScreen: isPlayerFullScreen || isLiveFullScreen, video: videoChrome)
  }
  private var isInnerPortraitVideoStatusBarHidden: Bool {
    guard isInnerPortrait, canGoBack else { return false }
    if isPlayerFullScreen || isLiveFullScreen || (videoChrome?["fullScreen"] as? Bool ?? false) {
      return true
    }
    guard let video = videoChrome else { return false }
    return !(video["collapsed"] as? Bool ?? false)
      && !(video["paused"] as? Bool ?? false)
  }
  private var sentVerticalBarHidden = false
  private var sentInnerPortraitStatusHidden = false
  private var videoRailStatusBarStyle: UIStatusBarStyle?
  private var surfaceDarkAppearance = false
  private var followSystemAppearance = true
  private var surfaceColor: UIColor?

  private var isInnerPortraitVideoDarkOverride: Bool {
    isInnerPortrait && canGoBack && videoChrome != nil
      && !(videoChrome?["collapsed"] as? Bool ?? false)
  }

  private func effectiveStatusInterfaceStyle() -> UIUserInterfaceStyle {
    if isInnerPortraitVideoDarkOverride {
      return .dark
    }
    if followSystemAppearance {
      return .unspecified
    }
    return surfaceDarkAppearance ? .dark : .light
  }

  private func effectiveFlutterInterfaceStyle() -> UIUserInterfaceStyle {
    if followSystemAppearance {
      if isInnerPortraitVideoDarkOverride {
        // Keep Flutter aligned with real system appearance while ancestors
        // override to .dark for crisp white status icons over dark video.
        let systemStyle = view.window?.traitCollection.userInterfaceStyle ?? .unspecified
        if systemStyle != .unspecified { return systemStyle }
        return surfaceDarkAppearance ? .dark : .light
      }
      return .unspecified
    }
    return surfaceDarkAppearance ? .dark : .light
  }

  @discardableResult
  private func applySurfaceAppearanceStyle() -> Bool {
    let uiStyle = effectiveStatusInterfaceStyle()
    let flutterStyle = effectiveFlutterInterfaceStyle()
    let uiStyleChanged = overrideUserInterfaceStyle != uiStyle
      || navigationHost?.overrideUserInterfaceStyle != uiStyle
    if overrideUserInterfaceStyle != uiStyle {
      overrideUserInterfaceStyle = uiStyle
    }
    if navigationHost?.overrideUserInterfaceStyle != uiStyle {
      navigationHost?.overrideUserInterfaceStyle = uiStyle
    }
    if flutterViewController.overrideUserInterfaceStyle != flutterStyle {
      flutterViewController.overrideUserInterfaceStyle = flutterStyle
    }
    return uiStyleChanged
  }

  func systemInterfaceStyleDidChange(_ style: UIUserInterfaceStyle) {
    guard followSystemAppearance else { return }
    applySurfaceAppearanceStyle()
  }

  private func applyStatusBarAppearanceUpdate(animated: Bool) {
    let apply = {
      self.setNeedsStatusBarAppearanceUpdate()
      self.navigationHost?.setNeedsStatusBarAppearanceUpdate()
    }
    if animated {
      UIView.animate(withDuration: 0.25, animations: apply)
    } else {
      apply()
    }
  }

  private func statusBarStyleOverVideoDetails() -> UIStatusBarStyle? {
    if isInnerPortrait, canGoBack, let video = videoChrome {
      if video["collapsed"] as? Bool == true {
        let dark = video["detailsBackgroundDark"] as? Bool ?? false
        return dark ? .lightContent : .darkContent
      }
      return .lightContent
    }
    guard canGoBack, let side = layoutRailSide, let window = view.window,
      let video = videoChrome, let dark = video["detailsBackgroundDark"] as? Bool else { return nil }
    let style: UIStatusBarStyle = dark ? .lightContent : .darkContent
    if video["collapsed"] as? Bool == true { return style }
    guard let player = DuoRailPlacement.videoFrame(in: window.bounds,
      from: video["frame"] as? [String: Double]) else { return nil }
    let inset = side == .left ? window.safeAreaInsets.left : window.safeAreaInsets.right
    // In a split layout the status rail can sit over the details pane while
    // Flutter requests a light status bar for the black player header.
    return DuoRailPlacement.overlapsRail(player, in: window.bounds, side: side,
      railWidth: max(72, inset)) ? nil : style
  }

  private func verticalBarDidChange(forceStatusUpdate: Bool = false) {
    updateTabBarVisibility(animated: true)
    let hidden = isVerticalBarHidden
    let innerHidden = isInnerPortraitVideoStatusBarHidden
    let style = statusBarStyleOverVideoDetails()
    let styleChanged = style != videoRailStatusBarStyle
    videoRailStatusBarStyle = style
    let uiStyleChanged = applySurfaceAppearanceStyle()
    let innerHiddenChanged = innerHidden != sentInnerPortraitStatusHidden
    sentInnerPortraitStatusHidden = innerHidden
    guard hidden != sentVerticalBarHidden else {
      if innerHiddenChanged {
        applyStatusBarAppearanceUpdate(animated: true)
      } else if forceStatusUpdate || styleChanged || uiStyleChanged {
        applyStatusBarAppearanceUpdate(animated: false)
      }
      return
    }
    sentVerticalBarHidden = hidden
    applyStatusBarAppearanceUpdate(animated: true)
    channel?.invokeMethod("verticalBarHidden", arguments: hidden)
  }

  private var mainHidesStatusBar = false {
    didSet {
      guard mainHidesStatusBar != oldValue else { return }
      statusBarDidChange()
      // The top inset was held while the status bar was hidden. Once it is
      // shown and laid out again, send the real insets, in case they changed
      // in the meantime (a rotation) without another safe area change.
      if !mainHidesStatusBar {
        DispatchQueue.main.async { [weak self] in
          guard let self, let host = self.safeAreaHost else { return }
          self.publishSafeArea(host.view.safeAreaInsets, of: host)
        }
      }
    }
  }

  private func statusBarDidChange() {
    UIView.animate(withDuration: 0.25) { self.setNeedsStatusBarAppearanceUpdate() }
  }

  override var childForStatusBarHidden: UIViewController? {
    hasVerticalBar || (isInnerPortrait && canGoBack && videoChrome != nil)
      || isInnerPortraitVideoStatusBarHidden || mainHidesStatusBar
      ? nil : super.childForStatusBarHidden
  }

  override var prefersStatusBarHidden: Bool {
    if hasVerticalBar { return isVerticalBarHidden }
    if isInnerPortraitVideoStatusBarHidden { return true }
    return mainHidesStatusBar || super.prefersStatusBarHidden
  }

  override var childForStatusBarStyle: UIViewController? {
    videoRailStatusBarStyle == nil ? super.childForStatusBarStyle : nil
  }

  override var preferredStatusBarStyle: UIStatusBarStyle {
    videoRailStatusBarStyle ?? super.preferredStatusBarStyle
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    updateBackButton()
    // The vertical bar edge stays set while the status bar is hidden, and
    // changes when the device folds or unfolds.
    let side = DuoRailSide.resolve(in: view)
    let edgeChanged = layoutRailSide != side
    layoutRailSide = side
    let hasVerticalBar = side != nil
    if hasVerticalBar != self.hasVerticalBar {
      self.hasVerticalBar = hasVerticalBar
      channel?.invokeMethod("rightRailDevice", arguments: hasVerticalBar)
    }
    let innerPortraitNow = isInnerPortrait
    if innerPortraitNow != reportedInnerPortrait {
      reportedInnerPortrait = innerPortraitNow
      channel?.invokeMethod("innerPortrait", arguments: innerPortraitNow)
    }
    if edgeChanged, let host = safeAreaHost {
      publishSafeArea(host.view.safeAreaInsets, of: host)
    }
    verticalBarDidChange()
  }

  // The tabs do not forward appearance callbacks, so deliver this controller's
  // appearance to Flutter directly. FlutterViewController creates its rendering
  // surface in viewWillAppear only once the viewport size is known, and
  // otherwise only on first layout or scene activation while active; on device
  // both can be missed at launch, leaving the launch screen up. The first
  // appearance is therefore delivered after this view is in the window and laid
  // out.
  private var hasFlutterAppeared = false

  override func viewWillAppear(_ animated: Bool) {
    super.viewWillAppear(animated)
    if hasFlutterAppeared {
      flutterViewController.beginAppearanceTransition(true, animated: animated)
    }
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    updateBackButton()
    verticalBarDidChange(forceStatusUpdate: true)
    if hasFlutterAppeared {
      flutterViewController.endAppearanceTransition()
    } else {
      hasFlutterAppeared = true
      flutterViewController.view.layoutIfNeeded()
      flutterViewController.beginAppearanceTransition(true, animated: false)
      flutterViewController.endAppearanceTransition()
    }
  }

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    flutterViewController.beginAppearanceTransition(false, animated: animated)
  }

  override func viewDidDisappear(_ animated: Bool) {
    super.viewDidDisappear(animated)
    flutterViewController.endAppearanceTransition()
  }
}

/// A tab's content controller; it only holds the shared Flutter view controller
/// and forwards system appearance queries to it. Appearance callbacks are not
/// forwarded, so moving Flutter between tabs does not pause the engine.
final class FlutterHostViewController: UIViewController {
  override var shouldAutomaticallyForwardAppearanceMethods: Bool { false }
  override var childForStatusBarStyle: UIViewController? { children.first }
  override var childForStatusBarHidden: UIViewController? { children.first }
  override var childForHomeIndicatorAutoHidden: UIViewController? { children.first }
  override var childForScreenEdgesDeferringSystemGestures: UIViewController? {
    children.first
  }
  override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
    children.first?.supportedInterfaceOrientations ?? super.supportedInterfaceOrientations
  }

  private weak var flutterSurface: UIView?
  func setFlutterSurface(_ surface: UIView?) {
    guard flutterSurface !== surface else { return }
    flutterSurface = surface
    if let child = children.first { placeFlutterView(child) }
  }

  private func placeFlutterView(_ child: UIViewController) {
    let target = flutterSurface ?? view!
    guard child.view.superview !== target else { return }
    child.view.removeFromSuperview()
    child.view.translatesAutoresizingMaskIntoConstraints = false
    target.addSubview(child.view)
    NSLayoutConstraint.activate([
      child.view.leadingAnchor.constraint(equalTo: target.leadingAnchor),
      child.view.trailingAnchor.constraint(equalTo: target.trailingAnchor),
      child.view.topAnchor.constraint(equalTo: target.topAnchor),
      child.view.bottomAnchor.constraint(equalTo: target.bottomAnchor),
    ])
  }

  func embed(_ child: UIViewController) {
    if child.parent === self { placeFlutterView(child); return }
    child.willMove(toParent: nil)
    child.view.removeFromSuperview()
    child.removeFromParent()
    addChild(child)
    placeFlutterView(child)
    child.didMove(toParent: self)
    onSafeAreaChange?(view.safeAreaInsets)
  }

  /// The Flutter view reports no safe area when it is not the window's root
  /// controller, so the tab bar controller forwards this one to Dart.
  var onSafeAreaChange: ((UIEdgeInsets) -> Void)?

  /// Reserved regions are only known after layout.
  var onLayout: (() -> Void)?

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    if !children.isEmpty { onLayout?() }
  }

  override func viewSafeAreaInsetsDidChange() {
    super.viewSafeAreaInsetsDidChange()
    if !children.isEmpty { onSafeAreaChange?(view.safeAreaInsets) }
  }

  /// In the window with up-to-date insets, before the tab is first drawn.
  /// embed() skips its report while the host is outside the window, and the
  /// insets need not change on the way in, so report them here as well; the
  /// tab bar controller drops values it has already sent.
  override func viewIsAppearing(_ animated: Bool) {
    super.viewIsAppearing(animated)
    if !children.isEmpty { onSafeAreaChange?(view.safeAreaInsets) }
  }
}

extension Array {
  fileprivate subscript(safe index: Int) -> Element? {
    indices.contains(index) ? self[index] : nil
  }
}

/// Flutter paints the real page transition here, above the real UITabBar.
/// The root page leaves its rail transparent; detail pages paint it normally.
final class DuoFlutterSurfaceView: UIView {
  var railWidth: CGFloat = 0
  var railSide = DuoRailSide.right
  var passesRootRailTouches = false
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    let inRail = railSide == .left ? point.x <= bounds.minX + railWidth : point.x >= bounds.maxX - railWidth
    if passesRootRailTouches && inRail { return false }
    return super.point(inside: point, with: event)
  }
}

/// Normalized Flutter route progress; UIKit never estimates gesture duration.
struct DuoRailTransition {
  let id: Int
  let secondary: CGFloat
  let progress: CGFloat
  let slideOffset: CGFloat
  let active: Bool
  let returning: Bool
  let interactive: Bool
  let committed: Bool?
  let destinationSecondary: CGFloat?
  let searchSlideOut: Bool
  init?(_ arguments: Any?) {
    guard let map = arguments as? [String: Any], let id = map["id"] as? Int,
      let value = map["secondary"] as? Double, value.isFinite,
      let active = map["active"] as? Bool, let returning = map["returning"] as? Bool else { return nil }
    self.id = id
    secondary = min(1, max(0, CGFloat(value)))
    if let p = map["progress"] as? Double, p.isFinite {
      progress = min(1, max(0, CGFloat(p)))
    } else {
      progress = secondary
    }
    if let s = map["slideOffset"] as? Double, s.isFinite {
      slideOffset = min(1, max(0, CGFloat(s)))
    } else {
      slideOffset = 1 - progress
    }
    self.active = active
    self.returning = returning
    interactive = map["interactive"] as? Bool ?? false
    committed = (map["committed"] as? Bool) ?? (returning && !interactive ? true : nil)
    destinationSecondary = (map["destinationSecondary"] as? Double).map { min(1, max(0, CGFloat($0))) }
    searchSlideOut = map["searchSlideOut"] as? Bool ?? false
  }
}

struct DuoRailMotion {
  static func smooth(_ value: CGFloat) -> CGFloat {
    let x = min(1, max(0, value))
    return x * x * (3 - 2 * x)
  }
  // Interactive motion uses the route's position; released motion uses UIKit.
  static func dock(_ secondary: CGFloat) -> CGFloat { smooth(secondary / 0.55) }
}

// MARK: - Fold orientation policy

/// Fullscreen takes precedence over the inner display's normal persistent icons.
/// Either fullscreen signal is sufficient while Dart/native updates settle.
struct DuoStatusBarPolicy {
  static func followsVideoVisibility(inner: Bool, side: DuoRailSide?,
    windowSize: CGSize, screenSize: CGSize) -> Bool {
    if !inner { return true }
    // A split window is smaller than the physical inner display even after
    // orientation swaps its axes. Full inner windows and left splits retain
    // their persistent icons. Invalid/transitional sizes keep them visible.
    guard side == .right, windowSize.width.isFinite, windowSize.height.isFinite,
      screenSize.width.isFinite, screenSize.height.isFinite,
      min(windowSize.width, windowSize.height) > 0,
      min(screenSize.width, screenSize.height) > 0 else { return false }
    return min(windowSize.width, windowSize.height)
      < min(screenSize.width, screenSize.height) - 1
  }

  static func hidesStatusIcons(inner: Bool, side: DuoRailSide?,
    windowSize: CGSize, screenSize: CGSize,
    playerFullScreen: Bool, video: [String: Any]?) -> Bool {
    if playerFullScreen || (video?["fullScreen"] as? Bool ?? false) { return true }
    guard followsVideoVisibility(inner: inner, side: side,
      windowSize: windowSize, screenSize: screenSize), let video else { return false }
    return !(video["collapsed"] as? Bool ?? false)
      && !(video["paused"] as? Bool ?? false)
  }
}

// UIKit picks the inner display's orientation from the lock in effect before
// the device unfolds, so a portrait-only lock leaves the interface in the inner
// display's native orientation, rotated relative to the device. Release the
// lock as soon as the hinge leaves the closed state, before the scene moves to
// the inner display. Dart restores it after the device closes again.
class DuoFlutterViewController: FlutterViewController {
  private var isHingeOpen = false

  override func viewDidLoad() {
    let saved = PersistedSurfaceAppearance.load()
    if let saved {
      overrideUserInterfaceStyle = saved.overrideStyle
    }
    super.viewDidLoad()
    let systemStyle = view.window?.traitCollection.userInterfaceStyle ?? traitCollection.userInterfaceStyle
    let initialColor = saved?.resolvedSurfaceColor(systemStyle: systemStyle) ?? .systemBackground
    view.backgroundColor = initialColor
    if let saved, !saved.followSystem {
      splashScreenView?.overrideUserInterfaceStyle = saved.overrideStyle
    }
    splashScreenView?.backgroundColor = initialColor
    // UIHinge ships in the iOS 27.1 SDK (Xcode 27, Swift 6.4); older Xcode
    // versions build without hinge handling.
    #if compiler(>=6.4)
      if #available(iOS 27.1, *) {
        let interaction = UIHingeInteraction { [weak self] _, update in
          self?.hingeDidUpdate(update.hinge)
        }
        view.addInteraction(interaction)
      }
    #endif
  }

  #if compiler(>=6.4)
    @available(iOS 27.1, *)
    private func hingeDidUpdate(_ hinge: UIHinge?) {
      let isOpen = hinge.map { $0.status != .closed && $0.status != .unknown } ?? false
      guard isOpen != isHingeOpen else { return }
      isHingeOpen = isOpen
      setNeedsUpdateOfSupportedInterfaceOrientations()
      // Flutter also stores the lock as the scene's geometry preference, which
      // UIKit uses when the scene moves to the inner display. Clear it while the
      // scene is still on the outer display, where programmatic changes are
      // allowed.
      if isOpen, let windowScene = view.window?.windowScene {
        windowScene.requestGeometryUpdate(.iOS(interfaceOrientations: .all))
      }
    }
  #endif

  override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
    isHingeOpen ? .all : super.supportedInterfaceOrientations
  }

  // When hosted in NativeTabBarController, UIKit reads orientations from the
  // root controller, so forward Flutter's update requests to it.
  @available(iOS 16.0, *)
  override func setNeedsUpdateOfSupportedInterfaceOrientations() {
    super.setNeedsUpdateOfSupportedInterfaceOrientations()
    if let root = view.window?.rootViewController, root !== self {
      root.setNeedsUpdateOfSupportedInterfaceOrientations()
    }
  }
}


// MARK: - System-managed page navigation and actions

/// UIKit owns the bar geometry, including the space below Duo's status icons.
/// Flutter keeps its own route stack and receives all button actions.
/// A transparent, noninteractive navigation item supplies UIKit's real leading
/// control position. UIKit moves it below status icons and expanded Live Activities.
@available(iOS 26.0, *)
private final class DuoNavigationAnchorView: UIView {
  var geometryChanged: (() -> Void)?
  private var lastFrame: CGRect?
  override func layoutSubviews() {
    super.layoutSubviews()
    guard let window else { return }
    let frame = convert(bounds, to: window)
    if lastFrame != frame {
      lastFrame = frame
      geometryChanged?()
    }
  }
  override func didMoveToWindow() {
    super.didMoveToWindow()
    lastFrame = nil
    setNeedsLayout()
  }
}

@available(iOS 26.0, *)
private final class DuoRailDisplayLinkTarget: NSObject {
  var tick: (() -> Void)?
  @objc func refresh() { tick?() }
}

@available(iOS 26.0, *)
private struct DuoGlassMenuItem: Identifiable, Equatable {
  var id: String
  var title: String
  var symbol: String? = nil
  var destructive = false
  var enabled = true
}

// These controls use Apple's glass renderer and interaction directly. No
// isHighlighted overrides, pressed backgrounds, transforms or custom ButtonStyle.
@available(iOS 26.0, *)
private struct DuoGlassAction: Identifiable, Equatable {
  var id: String
  var symbol: String
  var title: String
  var count: String? = nil
  var enabled = true
  var selected = false
  var color: UIColor = .label
  var tintColor: UIColor? = nil
  var badge: String? = nil
  var menu: [DuoGlassMenuItem] = []
  var height: CGFloat { count == nil ? 44 : 48 }
  var horizontalWidth: CGFloat {
    guard let count, !count.isEmpty else { return 44 }
    return max(56, CGFloat(count.count) * 7 + 40)
  }
}

@available(iOS 26.0, *)
private struct DuoGlassState: Equatable {
  var commands: [DuoGlassAction] = []
  var fullscreen: DuoGlassAction? = nil
  var topExtras: [DuoGlassAction] = []
  var overflow: [DuoGlassAction] = []
  var visible = false
  var enabled = true
  var standalone = false
  var horizontal = false
  var blurRadius: CGFloat = 0
}

@available(iOS 26.0, *)
private final class DuoGlassModel: ObservableObject {
  @Published private(set) var state = DuoGlassState()
  var onAction: ((String) -> Void)?
  func update(_ value: DuoGlassState, animated: Bool, completion: (() -> Void)? = nil) {
    guard value != state else { completion?(); return }
    if animated && !UIAccessibility.isReduceMotionEnabled {
      // Use the system's default animation and glass transitions. The renderer
      // handles materialization and geometry; the app never scales the surface.
      withAnimation(completionCriteria: .removed) { state = value } completion: { completion?() }
    } else {
      var transaction = Transaction(animation: nil)
      transaction.disablesAnimations = true
      withTransaction(transaction) { state = value }
      completion?()
    }
  }
}

@available(iOS 26.0, *)
private struct DuoGlassControls: View {
  @ObservedObject var model: DuoGlassModel
  @Namespace private var glassNamespace
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private func controlLabel(_ action: DuoGlassAction) -> some View {
      Group {
        if model.state.horizontal {
          HStack(spacing: action.count == nil ? 0 : 4) {
            Image(systemName: action.symbol)
              .font(.system(size: 18))
              .contentTransition(.identity)
              .transaction { $0.animation = nil }
            if let count = action.count {
              Text(count).font(.caption).lineLimit(1).minimumScaleFactor(0.75)
                .transaction { $0.animation = nil }
            }
          }
          .frame(width: action.horizontalWidth, height: 44)
        } else {
          VStack(spacing: action.count == nil ? 0 : 3) {
            Image(systemName: action.symbol)
              .font(.system(size: 18.5))
              .contentTransition(.identity)
              .transaction { $0.animation = nil }
            if let count = action.count {
              Text(count).font(.caption).lineLimit(1).minimumScaleFactor(0.7)
                .transaction { $0.animation = nil }
            }
          }
          .frame(width: 44, height: action.height)
        }
      }
      .foregroundStyle(Color(uiColor: action.color))
      .contentShape(Capsule())
  }

  private func control(_ action: DuoGlassAction, union: String, glassID: String) -> some View {
    Group {
      if action.id == "railMore" {
        Menu {
          ForEach(model.state.overflow) { choice in
            Button { model.onAction?(choice.id) } label: {
              Label(choice.title, systemImage: choice.symbol)
            }
            .disabled(!choice.enabled)
          }
        } label: {
          controlLabel(action)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
      } else if !action.menu.isEmpty {
        Menu {
          ForEach(action.menu) { choice in
            Button(role: choice.destructive ? .destructive : nil) {
              model.onAction?(choice.id)
            } label: {
              if let symbol = choice.symbol, !symbol.isEmpty {
                Label(choice.title, systemImage: symbol)
              } else {
                Text(choice.title)
              }
            }
            .disabled(!choice.enabled)
          }
        } label: {
          controlLabel(action)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
      } else {
        Button { model.onAction?(action.id) } label: { controlLabel(action) }
      }
    }
    .buttonStyle(.plain)
    .overlay(alignment: .topTrailing) {
      if let badge = action.badge {
        Text(badge.isEmpty ? "•" : badge)
          .font(.system(size: 9, weight: .semibold))
          .foregroundStyle(.white).padding(.horizontal, 4)
          .background(.red, in: Capsule()).allowsHitTesting(false)
          .transaction { $0.animation = nil }
      }
    }
    // Apple documents interactive() as providing the same fluid reaction as
    // the built-in glass ButtonStyle, including on custom-sized controls.
    .glassEffect(
      action.tintColor.map { Glass.regular.tint(Color(uiColor: $0)).interactive() }
        ?? Glass.regular.interactive(),
      in: .capsule
    )
    .glassEffectUnion(id: union, namespace: glassNamespace)
    .glassEffectID(glassID, in: glassNamespace)
    .glassEffectTransition(
      reduceMotion || model.state.standalone || union == "fullscreen" || union.hasPrefix("extra-")
        ? .materialize : .matchedGeometry
    )
    .disabled(!action.enabled)
    .accessibilityLabel(action.title)
    .accessibilityValue(action.count ?? "")
    .accessibilityAddTraits(action.selected ? .isSelected : [])
    .accessibilityIdentifier("piliplus.glass.\(action.id)")
  }

  var body: some View {
    GlassEffectContainer(spacing: 8) {
      if model.state.horizontal {
        HStack(spacing: 10) {
          if model.state.visible {
            if !model.state.commands.isEmpty {
              HStack(spacing: 0) {
                ForEach(Array(model.state.commands.enumerated()), id: \.offset) { index, action in
                  control(action, union: "commands", glassID: "command-\(index)")
                }
              }
            }
            if let fullscreen = model.state.fullscreen {
              control(fullscreen, union: "fullscreen", glassID: "fullscreen")
            }
            ForEach(model.state.topExtras) { extra in
              control(extra, union: "extra-\(extra.id)", glassID: "extra-\(extra.id)")
            }
          }
        }
      } else {
        VStack(spacing: 12) {
          if model.state.visible {
            VStack(spacing: 0) {
              ForEach(Array(model.state.commands.enumerated()), id: \.offset) { index, action in
                control(action, union: "commands", glassID: "command-\(index)")
              }
            }
            if let fullscreen = model.state.fullscreen {
              control(fullscreen, union: "fullscreen", glassID: "fullscreen")
            }
            ForEach(model.state.topExtras) { extra in
              control(extra, union: "extra-\(extra.id)", glassID: "extra-\(extra.id)")
            }
          }
        }
      }
    }
    .blur(radius: model.state.blurRadius)
    .frame(
      maxWidth: .infinity,
      maxHeight: .infinity,
      alignment: model.state.horizontal ? .leading : .top
    )
  }
}

/// Persistent hosted content preserves SwiftUI's glass IDs and press state
/// across scroll updates. Empty slots pass touches through to the Flutter page.
@available(iOS 26.0, *)
private final class DuoGlassHost: UIView {
  let model = DuoGlassModel()
  private var hostingContent: UIView?
  private var overlayController: UIHostingController<DuoGlassControls>?
  private var appearanceGeneration = 0
  private var pendingAppearance: (state: DuoGlassState, generation: Int, completion: (() -> Void)?)?
  private var appearanceLink: CADisplayLink?
  private var hiddenFramePresented = false
  var hasPendingAppearance: Bool { pendingAppearance != nil }

  /// A hidden toolbar item detaches its custom view. Reattach an empty glass
  /// container before starting SwiftUI's insertion, otherwise it first renders
  /// already visible. The display clock commits a hidden frame, not a guessed
  /// time delay. Every new request invalidates older animation completions.
  func updateStandalone(_ value: DuoGlassState, animated: Bool, reattaching: Bool = false,
    completion: (() -> Void)? = nil) {
    appearanceGeneration += 1
    let generation = appearanceGeneration
    stopAppearanceClock()
    pendingAppearance = nil
    if value.visible && (!model.state.visible || (reattaching && window == nil))
      && animated && !UIAccessibility.isReduceMotionEnabled {
      var hidden = value
      hidden.visible = false
      model.update(hidden, animated: false)
      pendingAppearance = (value, generation, completion)
      startAppearanceClock()
    } else {
      model.update(value, animated: animated) { [weak self] in
        guard self?.appearanceGeneration == generation else { return }
        completion?()
      }
    }
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil { stopAppearanceClock() }
    else { startAppearanceClock() }
  }

  private func startAppearanceClock() {
    guard window != nil, pendingAppearance != nil, appearanceLink == nil else { return }
    setNeedsLayout()
    let target = DuoRailDisplayLinkTarget()
    target.tick = { [weak self] in
      guard let self else { return }
      guard self.window != nil, !self.bounds.isEmpty else {
        self.stopAppearanceClock()
        return
      }
      self.layoutIfNeeded()
      self.hostingContent?.layoutIfNeeded()
      guard self.hiddenFramePresented else {
        self.hiddenFramePresented = true
        return
      }
      let pending = self.pendingAppearance
      self.pendingAppearance = nil
      self.stopAppearanceClock()
      guard let pending, pending.generation == self.appearanceGeneration else { return }
      self.model.update(pending.state, animated: true) { [weak self] in
        guard self?.appearanceGeneration == pending.generation else { return }
        pending.completion?()
      }
    }
    let link = CADisplayLink(target: target, selector: #selector(DuoRailDisplayLinkTarget.refresh))
    link.add(to: .main, forMode: .common)
    appearanceLink = link
  }

  private func stopAppearanceClock() {
    appearanceLink?.invalidate()
    appearanceLink = nil
    hiddenFramePresented = false
  }

  deinit { appearanceLink?.invalidate() }

  func install(inWindowRail: Bool = false) {
    guard hostingContent == nil else { return }
    let content: UIView
    if inWindowRail {
      // UIKit positions this overlay inside the window's rail. Forwarding the
      // root safe area to SwiftUI shifts the glass inside its 44 pt host.
      let controller = UIHostingController(rootView: DuoGlassControls(model: model))
      controller.safeAreaRegions = []
      // This glass overlay is view-only. Keep it out of the navigation
      // controller's containment, which controls the system tab bar layering.
      overlayController = controller
      content = controller.view
    } else {
      content = UIHostingConfiguration { DuoGlassControls(model: model).ignoresSafeArea() }
        .margins(.all, 0).makeContentView()
    }
    content.backgroundColor = .clear
    content.clipsToBounds = false
    addSubview(content)
    content.frame = bounds
    content.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    hostingContent = content
    clipsToBounds = false
  }
  override var intrinsicContentSize: CGSize {
    if model.state.horizontal {
      let base = model.state.commands.reduce(CGFloat.zero) { $0 + $1.horizontalWidth }
      var total = base
      var hasPrev = base > 0
      if let fullscreen = model.state.fullscreen {
        total += (hasPrev ? 10 : 0) + fullscreen.horizontalWidth
        hasPrev = true
      }
      for extra in model.state.topExtras {
        total += (hasPrev ? 10 : 0) + extra.horizontalWidth
        hasPrev = true
      }
      return CGSize(width: total, height: 44)
    }
    let base = model.state.commands.reduce(CGFloat.zero) { $0 + $1.height }
    let full: CGFloat = model.state.fullscreen == nil ? 0 : 56
    let extras = model.state.topExtras.reduce(CGFloat.zero) { $0 + 12 + $1.height }
    return CGSize(width: 44, height: base + full + extras)
  }
  override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
    let state = model.state
    guard state.visible, state.enabled else { return false }
    if state.horizontal {
      guard point.y >= 0, point.y <= 44 else { return false }
      var x: CGFloat = 0
      let base = state.commands.reduce(CGFloat.zero) { $0 + $1.horizontalWidth }
      if base > 0 {
        if point.x >= 0 && point.x <= base { return true }
        x = base
      }
      if let fullscreen = state.fullscreen {
        let left = x > 0 ? x + 10 : 0
        let right = left + fullscreen.horizontalWidth
        if point.x >= left && point.x <= right { return true }
        x = right
      }
      for extra in state.topExtras {
        let left = x > 0 ? x + 10 : 0
        let right = left + extra.horizontalWidth
        if point.x >= left && point.x <= right { return true }
        x = right
      }
      return false
    }
    guard point.x >= 0, point.x <= 44 else { return false }
    var y = state.commands.reduce(CGFloat.zero) { $0 + $1.height }
    if y > 0 && point.y >= 0 && point.y <= y { return true }
    if let fullscreen = state.fullscreen {
      let top = y + 12
      let bottom = top + fullscreen.height
      if point.y >= top && point.y <= bottom { return true }
      y = bottom
    }
    for extra in state.topExtras {
      let top = y + 12
      let bottom = top + extra.height
      if point.y >= top && point.y <= bottom { return true }
      y = bottom
    }
    return false
  }
}

/// Native iOS 26 Liquid Glass search capsule used on Home in inner-portrait mode.
@available(iOS 26.0, *)
private final class DuoGlassSearchModel: ObservableObject {
  @Published var placeholder: String = "搜索"
  @Published var visible: Bool = false
  @Published var blurRadius: CGFloat = 0
  var onTap: (() -> Void)?
}

@available(iOS 26.0, *)
private struct DuoGlassSearchPill: View {
  @ObservedObject var model: DuoGlassSearchModel
  @Namespace private var glassNamespace

  var body: some View {
    GlassEffectContainer {
      if model.visible {
        Button { model.onTap?() } label: {
          HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
              .font(.system(size: 16, weight: .medium))
              .foregroundStyle(.secondary)
            Text(model.placeholder.isEmpty ? "搜索" : model.placeholder)
              .font(.system(size: 15))
              .foregroundStyle(.secondary)
              .lineLimit(1)
              .truncationMode(.tail)
            Spacer(minLength: 0)
          }
          .padding(.horizontal, 14)
          .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
          .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(Glass.regular.interactive(), in: .capsule)
        .glassEffectID("searchPill", in: glassNamespace)
        .glassEffectTransition(.materialize)
        .accessibilityLabel(model.placeholder.isEmpty ? "搜索" : model.placeholder)
        .accessibilityIdentifier("piliplus.glass.searchPill")
      }
    }
    .blur(radius: model.blurRadius)
    .frame(maxWidth: .infinity, maxHeight: 44)
  }
}

@available(iOS 26.0, *)
private final class DuoGlassSearchHost: UIView {
  let model = DuoGlassSearchModel()
  private var overlayController: UIHostingController<DuoGlassSearchPill>?

  func install() {
    guard overlayController == nil else { return }
    let controller = UIHostingController(rootView: DuoGlassSearchPill(model: model))
    controller.safeAreaRegions = []
    controller.view.backgroundColor = .clear
    controller.view.clipsToBounds = false
    overlayController = controller
    addSubview(controller.view)
    controller.view.frame = bounds
    controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    clipsToBounds = false
  }

  func update(visible: Bool, placeholder: String, blurRadius: CGFloat, animated: Bool) {
    let changed = model.visible != visible || model.placeholder != placeholder
      || abs(model.blurRadius - blurRadius) > 0.05
    guard changed else { return }
    let apply = {
      self.model.visible = visible
      self.model.placeholder = placeholder
      self.model.blurRadius = blurRadius
    }
    if animated && !UIAccessibility.isReduceMotionEnabled {
      withAnimation(.spring(duration: 0.28, bounce: 0.08)) { apply() }
    } else {
      var transaction = Transaction(animation: nil)
      transaction.disablesAnimations = true
      withTransaction(transaction) { apply() }
    }
  }
}

/// Native iOS 26 Liquid Glass interactive search bar used on Search & SearchResult pages.
@available(iOS 26.0, *)
private final class DuoGlassSearchBarModel: ObservableObject {
  @Published var visible: Bool = false
  @Published var editable: Bool = true
  @Published var showsBack: Bool = false
  @Published var text: String = ""
  @Published var hint: String = "搜索"
  @Published var showUid: Bool = false
  @Published var enabled: Bool = true
  @Published var accentColor: UIColor = .systemBlue
  @Published var onAccentColor: UIColor = .white
  var onBack: (() -> Void)?
  var onTextChanged: ((String) -> Void)?
  var onSubmit: ((String) -> Void)?
  var onClear: (() -> Void)?
  var onUidTap: (() -> Void)?
  var onTapReadOnly: (() -> Void)?
}

@available(iOS 26.0, *)
private struct DuoGlassSearchBarView: View {
  @ObservedObject var model: DuoGlassSearchBarModel
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Namespace private var glassNamespace

  private var morphTransition: GlassEffectTransition {
    reduceMotion ? .materialize : .matchedGeometry
  }

  var body: some View {
    GlassEffectContainer(spacing: 8) {
      if model.visible {
        HStack(spacing: 8) {
          if model.showsBack {
            Button {
              model.onBack?()
            } label: {
              Image(systemName: "chevron.backward")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(Glass.regular.interactive(), in: .circle)
            .glassEffectID("searchBack", in: glassNamespace)
            .glassEffectTransition(morphTransition)
            .accessibilityLabel("返回")
            .accessibilityIdentifier("piliplus.glass.searchBack")
          }

          // Single persistent Liquid Glass capsule across Search <-> SearchResult
          // so switching editable/read-only smoothly morphs width and merges/buds
          // trailing action circles without tearing down the glass surface.
          HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
              .font(.system(size: 15, weight: .medium))
              .foregroundStyle(.secondary)
              .frame(width: 18, height: 18)
            ZStack(alignment: .leading) {
              Text(model.text.isEmpty ? (model.hint.isEmpty ? "搜索" : model.hint) : model.text)
                .font(.system(size: 15))
                .foregroundStyle(model.text.isEmpty ? .secondary : .primary)
                .lineLimit(1)
                .truncationMode(.tail)
                .opacity(model.editable ? 0 : 1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if model.editable && !model.text.isEmpty {
              Button {
                model.text = ""
                model.onClear?()
              } label: {
                Image(systemName: "xmark.circle.fill")
                  .font(.system(size: 16, weight: .regular))
                  .foregroundStyle(.secondary)
                  .frame(width: 28, height: 36)
                  .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .transition(.opacity.combined(with: .scale(scale: 0.72)))
              .accessibilityLabel("清空")
              .accessibilityIdentifier("piliplus.glass.searchClear")
            }
          }
          .padding(.leading, 14)
          .padding(.trailing, (model.editable && !model.text.isEmpty) ? 8 : 14)
          .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
          .contentShape(Capsule())
          .onTapGesture {
            if !model.editable && model.enabled {
              model.onTapReadOnly?()
            }
          }
          .glassEffect(Glass.regular.interactive(!model.editable), in: .capsule)
          .glassEffectID("searchCapsule", in: glassNamespace)
          .glassEffectTransition(morphTransition)
          .accessibilityElement(children: model.editable ? .contain : .combine)
          .accessibilityAddTraits(model.editable ? [] : .isButton)
          .accessibilityIdentifier(model.editable ? "piliplus.glass.searchBar" : "piliplus.glass.searchReadOnly")

          if model.editable && model.showUid {
            Button {
              model.onUidTap?()
            } label: {
              Image(systemName: "person")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(Glass.regular.interactive(), in: .circle)
            .glassEffectID("searchUid", in: glassNamespace)
            .glassEffectTransition(morphTransition)
            .accessibilityLabel("UID搜索用户")
            .accessibilityIdentifier("piliplus.glass.searchUid")
          }

          if model.editable {
            Button {
              model.onSubmit?(model.text)
            } label: {
              Image(systemName: "magnifyingglass")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color(uiColor: model.onAccentColor))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .glassEffect(
              Glass.regular.tint(Color(uiColor: model.accentColor)).interactive(),
              in: .circle)
            .glassEffectID("searchSubmit", in: glassNamespace)
            .glassEffectTransition(morphTransition)
            .accessibilityLabel("搜索")
            .accessibilityIdentifier("piliplus.glass.searchSubmit")
          }
        }
        .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
      }
    }
    .frame(maxWidth: .infinity, maxHeight: 44)
  }
}

private final class DuoPassThroughContainerView: UIView {
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    let hit = super.hitTest(point, with: event)
    return hit === self ? nil : hit
  }
}

@available(iOS 26.0, *)
private final class DuoGlassSearchBarHost: UIView, UITextFieldDelegate {
  let model = DuoGlassSearchBarModel()
  private var overlayController: UIHostingController<DuoGlassSearchBarView>?
  private let textField = UITextField(frame: .zero)
  private var textFieldTransitionGeneration = 0

  func install() {
    guard overlayController == nil else { return }
    let controller = UIHostingController(rootView: DuoGlassSearchBarView(model: model))
    controller.safeAreaRegions = []
    controller.view.backgroundColor = .clear
    controller.view.clipsToBounds = false
    overlayController = controller
    addSubview(controller.view)
    controller.view.frame = bounds
    controller.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    clipsToBounds = false

    textField.borderStyle = .none
    textField.backgroundColor = .clear
    textField.font = .systemFont(ofSize: 15)
    textField.textColor = .label
    textField.returnKeyType = .search
    textField.enablesReturnKeyAutomatically = false
    textField.autocorrectionType = .no
    textField.autocapitalizationType = .none
    textField.clearButtonMode = .never
    textField.delegate = self
    textField.isHidden = true
    textField.alpha = 0
    textField.accessibilityIdentifier = "piliplus.glass.searchTextField"
    textField.addTarget(self, action: #selector(editingChanged), for: .editingChanged)
    addSubview(textField)
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    layoutTextField()
  }

  private func layoutTextField() {
    let leftButtonsWidth: CGFloat = model.showsBack ? 52 : 0
    let rightButtonsWidth: CGFloat = (model.editable ? 52 : 0) + (model.editable && model.showUid ? 52 : 0)
    let innerLeft: CGFloat = 14 + 18 + 8
    let innerRight: CGFloat = (model.editable && !model.text.isEmpty) ? 38 : 14
    let x = leftButtonsWidth + innerLeft
    let maxRight = bounds.width - rightButtonsWidth - innerRight
    textField.frame = CGRect(x: x, y: 4, width: max(20, maxRight - x), height: 36)
  }

  @objc private func editingChanged() {
    guard textField.markedTextRange == nil else { return }
    let value = textField.text ?? ""
    if model.text != value {
      model.text = value
      layoutTextField()
    }
    model.onTextChanged?(value)
  }

  func textFieldShouldReturn(_ textField: UITextField) -> Bool {
    let value = textField.text ?? ""
    if model.text != value {
      model.text = value
    }
    model.onSubmit?(value)
    return true
  }

  func resignFocus() {
    if textField.isFirstResponder {
      textField.resignFirstResponder()
    }
    endEditing(true)
  }

  func update(
    visible: Bool,
    editable: Bool,
    showsBack: Bool,
    text: String,
    hint: String,
    showUid: Bool,
    enabled: Bool,
    accentColor: UIColor,
    onAccentColor: UIColor,
    focusRequest: Bool,
    resignRequest: Bool,
    animated: Bool
  ) {
    let wasVisible = model.visible
    let wasEditable = model.editable
    let reduceMotion = UIAccessibility.isReduceMotionEnabled
    let useMotion = animated && !reduceMotion
    let morphingMode = wasVisible && visible && wasEditable != editable

    let apply = {
      self.model.visible = visible
      self.model.editable = editable
      self.model.showsBack = showsBack
      if self.model.text != text {
        self.model.text = text
      }
      self.model.hint = hint
      self.model.showUid = showUid
      self.model.enabled = enabled
      self.model.accentColor = accentColor
      self.model.onAccentColor = onAccentColor
    }
    if useMotion {
      withAnimation(.spring(duration: 0.34, bounce: 0.12)) { apply() }
    } else {
      var transaction = Transaction(animation: nil)
      transaction.disablesAnimations = true
      withTransaction(transaction) { apply() }
    }

    textField.tintColor = accentColor
    textField.isEnabled = visible && editable && enabled
    let hintText = hint.isEmpty ? "搜索" : hint
    if textField.placeholder != hintText {
      textField.attributedPlaceholder = NSAttributedString(
        string: hintText,
        attributes: [.foregroundColor: UIColor.secondaryLabel, .font: UIFont.systemFont(ofSize: 15)])
    }
    if textField.markedTextRange == nil && (textField.text ?? "") != text {
      textField.text = text
    }

    textFieldTransitionGeneration += 1
    let generation = textFieldTransitionGeneration
    let wantsTextField = visible && editable
    if morphingMode && useMotion {
      if wantsTextField && textField.isHidden {
        textField.alpha = 0
        textField.isHidden = false
      }
      UIView.animate(
        withDuration: 0.34,
        delay: 0,
        usingSpringWithDamping: 0.88,
        initialSpringVelocity: 0.1,
        options: [.beginFromCurrentState, .allowUserInteraction]
      ) {
        self.layoutTextField()
        self.textField.alpha = wantsTextField ? 1 : 0
      } completion: { [weak self] _ in
        guard let self, self.textFieldTransitionGeneration == generation else { return }
        if !wantsTextField {
          self.textField.isHidden = true
        }
      }
    } else {
      textField.layer.removeAllAnimations()
      textField.isHidden = !wantsTextField
      textField.alpha = wantsTextField ? 1 : 0
      layoutTextField()
    }
    bringSubviewToFront(textField)

    if !visible || !editable || resignRequest {
      resignFocus()
    } else if focusRequest && enabled {
      DispatchQueue.main.async { [weak self] in
        guard let self, self.model.visible, self.model.editable, self.model.enabled,
          self.textField.window != nil, !self.textField.isFirstResponder else { return }
        self.textField.becomeFirstResponder()
      }
    }
  }
}

/// Computes safe top-row geometry on iPhone Duo inner portrait, accounting for
/// both the top-right status icons corner and any Dynamic Island / Live Activity
/// occlusion rects reported by UIKit.
@available(iOS 26.0, *)
private struct DuoInnerPortraitTopGeometry {
  let rowY: CGFloat
  let statusLeft: CGFloat
  let islands: [CGRect]

  static func resolve(in view: UIView) -> DuoInnerPortraitTopGeometry {
    let bounds = view.bounds
    var statusLeft = bounds.width - 134
    var resolvedRowY: CGFloat? = nil
    var statusMidY: CGFloat = 40
    var islands: [CGRect] = []
    #if compiler(>=6.4)
      if #available(iOS 27.1, *) {
        let bar = view.edgeInsets(for: .bar(onEdge: UIRectEdge.top, extent: 44))
        if bar.top.isFinite && bar.top > 0 {
          resolvedRowY = round(bar.top)
        }
        let regions = view.reservedRegions(kind: .occlusion).map(\.frame).filter {
          $0.minY < 130 && $0.height > 0 && $0.width > 0
        }
        var foundStatus = false
        for r in regions {
          let isRightStatusCorner = r.maxX >= bounds.width - 40 && r.width < bounds.width * 0.48
          if isRightStatusCorner {
            statusLeft = min(statusLeft, r.minX)
            if !foundStatus {
              statusMidY = r.midY
              foundStatus = true
            }
          } else {
            islands.append(r)
          }
        }
        if !foundStatus && bar.right.isFinite && bar.right > 40 {
          statusLeft = min(statusLeft, bounds.width - bar.right)
        }
      }
    #endif
    // Prefer UIKit's exact .bar(onEdge: .top, extent: 44) inset so 44pt glass
    // controls and 40pt UITabBar vertically align with the status icons.
    let rowY = max(12, resolvedRowY ?? round(statusMidY - 22))
    return DuoInnerPortraitTopGeometry(rowY: rowY, statusLeft: statusLeft, islands: islands)
  }

  /// Shifts a desired rect horizontally to dodge Dynamic Island, or drops it
  /// cleanly below an expanded Dynamic Island if no horizontal slot fits.
  func avoidIslands(rect: CGRect, minX: CGFloat, maxX: CGFloat) -> CGRect {
    guard !islands.isEmpty else { return rect }
    let paddedIslands = islands.map { $0.insetBy(dx: -8, dy: -6) }
    guard paddedIslands.contains(where: { $0.intersects(rect) }) else { return rect }
    let blocking = paddedIslands.filter { $0.intersects(rect) }
    let union = blocking.reduce(blocking[0]) { $0.union($1) }
    var candidate = rect
    // Prefer shifting left of the island if it fits within [minX, maxX].
    if union.minX - rect.width >= minX {
      candidate.origin.x = min(rect.minX, union.minX - rect.width)
      if !paddedIslands.contains(where: { $0.intersects(candidate) }) { return candidate }
    }
    // Otherwise try shifting right of the island.
    if union.maxX + rect.width <= maxX {
      candidate.origin.x = max(rect.minX, union.maxX)
      if !paddedIslands.contains(where: { $0.intersects(candidate) }) { return candidate }
    }
    // Expanded Dynamic Island blocks horizontal room: drop cleanly below it.
    let dropY = (islands.map(\.maxY).max() ?? rect.minY) + 8
    return CGRect(x: rect.origin.x, y: max(rect.origin.y, dropY), width: rect.width, height: rect.height)
  }
}

/// Stack container that only intercepts touches inside its interactive subviews.
/// Keeping its height constant avoids resizing SwiftUI's glass host on tab switch.
private final class DuoPassthroughStackView: UIStackView {
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    let hit = super.hitTest(point, with: event)
    return hit === self ? nil : hit
  }
}

@available(iOS 26.0, *)
private struct DuoTopTabBarState: Equatable {
  var visible = false
  var collapseProgress: CGFloat = 0
  var group = ""
  var titles: [String] = []
  var selected = 0
  var accentColor: UIColor = .tintColor
  var dark = false

  var isEffectivelyCollapsed: Bool { collapseProgress >= 0.5 }
}

/// 100% native iOS 26 UIKit UITabBar used as the floating top section bar.
/// Uses a single shared UITabBar instance across root groups ("home" / "dynamics")
/// so switching between groups with different widths continuously morphs (widens /
/// narrows) the Liquid Glass capsule, while same-width switches crossfade inner
/// options without any jump. Preserves Apple's full native Liquid Glass platter:
/// pressing & holding ANY tab (even unselected) lifts the chromatic loupe with
/// the accent color shining through behind the moving glass viewport.
@available(iOS 26.0, *)
private final class DuoTopTabBarBlurModel: ObservableObject {
  @Published var blurRadius: CGFloat = 0
  @Published var width: CGFloat = 0
}

@available(iOS 26.0, *)
private struct DuoTopTabBarRepresentable: UIViewRepresentable {
  let tabBar: UITabBar
  let width: CGFloat

  func makeUIView(context: Context) -> UITabBar { tabBar }
  func updateUIView(_ uiView: UITabBar, context: Context) {}

  func sizeThatFits(
    _ proposal: ProposedViewSize,
    uiView: UITabBar,
    context: Context
  ) -> CGSize? {
    CGSize(
      width: width > 1 ? width : (proposal.width ?? uiView.bounds.width),
      height: DuoTopTabBarHost.barFrameHeight
    )
  }
}

@available(iOS 26.0, *)
private struct DuoTopTabBarBlurContainer: View {
  let tabBar: UITabBar
  @ObservedObject var model: DuoTopTabBarBlurModel

  var body: some View {
    DuoTopTabBarRepresentable(tabBar: tabBar, width: model.width)
      .frame(
        width: model.width > 1 ? model.width : nil,
        height: DuoTopTabBarHost.barFrameHeight
      )
      .blur(radius: model.blurRadius)
  }
}

@available(iOS 26.0, *)
private final class DuoTopTabBarHost: UIView, UITabBarDelegate {
  var onSelect: ((String, Int) -> Void)?
  var onReselect: ((String, Int) -> Void)?
  private(set) var state = DuoTopTabBarState()

  // iOS 26 UITabBar reserves 21pt at the bottom of its bounds for the home
  // indicator margin (83pt default -> 62pt platter). Setting frame height to
  // 61pt yields an exact 40pt floating Liquid Glass capsule matching 2.2.1 (5872).
  static let platterHeight: CGFloat = 40
  static let barFrameHeight: CGFloat = 61
  private static let horizontalBarMargin: CGFloat = 42

  var preferredBarHeight: CGFloat { Self.barFrameHeight }

  private let tabBar = UITabBar()
  private let blurModel = DuoTopTabBarBlurModel()
  private lazy var blurHost: UIHostingController<DuoTopTabBarBlurContainer> = {
    let controller = UIHostingController(
      rootView: DuoTopTabBarBlurContainer(tabBar: tabBar, model: blurModel)
    )
    controller.view.backgroundColor = .clear
    controller.view.clipsToBounds = false
    controller.safeAreaRegions = []
    return controller
  }()
  private var appliedTitles: [String] = []
  private var activeGroup: String?
  private var appliedAccent: UIColor?
  private var appliedDark: Bool?
  private var isShown = false
  var isCurrentlyVisible: Bool { isShown }
  private var appliedCollapseProgress: CGFloat = 0
  private var collapseAnimator: UIViewPropertyAnimator?
  private var currentBarWidth: CGFloat = 0
  private var currentBarCenterX: CGFloat? = nil
  private var usesCustomCenterX = false
  private var currentAvailableWidth: CGFloat? = nil
  private var currentTopOffset: CGFloat = 12
  private var installed = false

  deinit {
    collapseAnimator?.stopAnimation(true)
  }

  func install() {
    guard !installed else { return }
    installed = true
    backgroundColor = .clear
    clipsToBounds = false
    tabBar.delegate = self
    tabBar.accessibilityIdentifier = "piliplus.topTabBar"
    tabBar.itemPositioning = .automatic
    let hostView = blurHost.view!
    hostView.alpha = 0
    hostView.isHidden = true
    addSubview(hostView)
  }

  func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
    guard state.visible, !state.isEffectivelyCollapsed, !state.group.isEmpty else { return }
    let index = item.tag
    guard index >= 0, index < state.titles.count else { return }
    if index == state.selected {
      onReselect?(state.group, index)
    } else {
      state.selected = index
      onSelect?(state.group, index)
    }
  }

  private func applyAppearance(accent: UIColor) {
    tabBar.tintColor = accent
    let appearance = UITabBarAppearance()
    appearance.configureWithDefaultBackground()
    let verticalCenter = UIOffset(horizontal: 0, vertical: -11)
    let normalAttrs: [NSAttributedString.Key: Any] = [
      .font: UIFont.systemFont(ofSize: 14, weight: .medium),
    ]
    let selectedAttrs: [NSAttributedString.Key: Any] = [
      .font: UIFont.systemFont(ofSize: 14, weight: .semibold),
      .foregroundColor: accent,
    ]
    for layout in [
      appearance.stackedLayoutAppearance,
      appearance.inlineLayoutAppearance,
      appearance.compactInlineLayoutAppearance,
    ] {
      layout.normal.titleTextAttributes = normalAttrs
      layout.selected.titleTextAttributes = selectedAttrs
      layout.normal.titlePositionAdjustment = verticalCenter
      layout.selected.titlePositionAdjustment = verticalCenter
    }
    tabBar.standardAppearance = appearance
    tabBar.scrollEdgeAppearance = appearance
  }

  private func targetBarWidth(for titles: [String], availableWidth: CGFloat? = nil) -> CGFloat {
    let widthLimit = availableWidth ?? bounds.width
    guard widthLimit > 1, !titles.isEmpty else { return max(0, widthLimit) }
    let font = UIFont.systemFont(ofSize: 14, weight: .semibold)
    let maxLabelWidth = titles.reduce(CGFloat(28)) { current, title in
      max(current, ceil((title as NSString).size(withAttributes: [.font: font]).width))
    }
    // Pure standard UITabBar sizing (~56pt per 2-char Chinese tab): keeps all
    // labels clear of the native selection pill, preserves exact 4pt concentric
    // capsule margins on end tabs, and gives Home (6 tabs) vs Dynamics (5 tabs)
    // distinct widths for continuous widen/narrow morphing.
    let perItemWidth = max(56, maxLabelWidth + 28)
    let maxPlatterWidth = max(120, widthLimit)
    let platterWidth = min(maxPlatterWidth, CGFloat(titles.count) * perItemWidth + 12)
    return platterWidth + Self.horizontalBarMargin
  }

  private func makeItems(for titles: [String]) -> [UITabBarItem] {
    titles.enumerated().map { idx, title -> UITabBarItem in
      let item = UITabBarItem(title: title, image: nil, tag: idx)
      item.titlePositionAdjustment = UIOffset(horizontal: 0, vertical: -11)
      return item
    }
  }

  private var barContainerView: UIView { blurHost.view! }

  private func applyBarGeometry(width: CGFloat, centerX: CGFloat? = nil) {
    guard width > 1 else { return }
    let resolvedCenterX = centerX ?? currentBarCenterX ?? bounds.midX
    currentBarWidth = width
    currentBarCenterX = resolvedCenterX
    if abs(blurModel.width - width) > 0.5 {
      var transaction = Transaction()
      transaction.disablesAnimations = true
      withTransaction(transaction) {
        blurModel.width = width
      }
    }
    let targetBounds = CGRect(x: 0, y: 0, width: width, height: Self.barFrameHeight)
    let targetCenter = CGPoint(x: resolvedCenterX, y: Self.barFrameHeight / 2)
    let container = barContainerView
    if container.bounds != targetBounds {
      container.bounds = targetBounds
    }
    if container.center != targetCenter {
      container.center = targetCenter
    }
    if tabBar.bounds != targetBounds {
      tabBar.bounds = targetBounds
    }
    if tabBar.center != CGPoint(x: width / 2, y: Self.barFrameHeight / 2) {
      tabBar.center = CGPoint(x: width / 2, y: Self.barFrameHeight / 2)
    }
  }

  private func collapseTransform(for progress: CGFloat, topOffset: CGFloat) -> CGAffineTransform {
    let p = min(max(0, progress), 1)
    if UIAccessibility.isReduceMotionEnabled || p <= 0.0001 {
      return .identity
    }
    let travel = topOffset + Self.platterHeight + 6
    return CGAffineTransform(translationX: 0, y: -travel * p)
  }

  private func collapseAlpha(for progress: CGFloat) -> CGFloat {
    let p = min(max(0, progress), 1)
    if UIAccessibility.isReduceMotionEnabled {
      return 1 - p
    }
    let fadeStart: CGFloat = 0.16
    let fadeEnd: CGFloat = 0.90
    if p <= fadeStart { return 1 }
    if p >= fadeEnd { return 0 }
    return 1 - (p - fadeStart) / (fadeEnd - fadeStart)
  }

  private func collapseBlurRadius(for progress: CGFloat) -> CGFloat {
    let p = min(max(0, progress), 1)
    guard !UIAccessibility.isReduceTransparencyEnabled, p > 0.005 else { return 0 }
    return p * 12
  }

  private func setBlurRadius(_ radius: CGFloat, animated: Bool) {
    if abs(blurModel.blurRadius - radius) < 0.05 { return }
    if animated {
      withAnimation(.spring(duration: 0.30, bounce: 0.1)) {
        blurModel.blurRadius = radius
      }
    } else {
      var transaction = Transaction()
      transaction.disablesAnimations = true
      withTransaction(transaction) {
        blurModel.blurRadius = radius
      }
    }
  }

  private func stopCollapseAnimator() {
    collapseAnimator?.stopAnimation(true)
    collapseAnimator = nil
  }

  private func applyCollapseState(progress: CGFloat, topOffset: CGFloat, animated: Bool) {
    let p = min(max(0, progress), 1)
    let targetTransform = collapseTransform(for: p, topOffset: topOffset)
    let targetAlpha = collapseAlpha(for: p)
    let targetBlur = collapseBlurRadius(for: p)
    let container = barContainerView
    container.isHidden = false
    container.isUserInteractionEnabled = p < 0.5
    tabBar.isUserInteractionEnabled = p < 0.5
    stopCollapseAnimator()

    setBlurRadius(targetBlur, animated: animated)
    if animated {
      let timing = UISpringTimingParameters(dampingRatio: 0.90)
      let animator = UIViewPropertyAnimator(duration: 0.30, timingParameters: timing)
      animator.addAnimations { [weak self] in
        guard let self else { return }
        self.barContainerView.transform = targetTransform
        self.barContainerView.alpha = targetAlpha
      }
      animator.addCompletion { [weak self] _ in
        self?.collapseAnimator = nil
      }
      collapseAnimator = animator
      animator.startAnimation()
    } else {
      container.transform = targetTransform
      container.alpha = targetAlpha
    }
  }

  func update(
    _ value: DuoTopTabBarState,
    topOffset: CGFloat,
    preferredCenterX: CGFloat? = nil,
    availableWidth: CGFloat? = nil,
    animated: Bool
  ) {
    let isVisible = value.visible && value.titles.count > 1 && !value.group.isEmpty
    let accentChanged = appliedAccent != value.accentColor || appliedDark != value.dark
    let wasVisible = isShown
    let previousProgress = appliedCollapseProgress
    let previousTopOffset = currentTopOffset
    let previousGroup = activeGroup
    state = value
    currentTopOffset = topOffset
    currentAvailableWidth = availableWidth
    usesCustomCenterX = preferredCenterX != nil

    if accentChanged {
      appliedAccent = value.accentColor
      appliedDark = value.dark
      applyAppearance(accent: value.accentColor)
    }

    let shouldAnimate = animated && !UIAccessibility.isReduceMotionEnabled

    let container = barContainerView
    if !isVisible {
      isShown = false
      appliedCollapseProgress = 0
      activeGroup = nil
      container.isUserInteractionEnabled = false
      tabBar.isUserInteractionEnabled = false
      stopCollapseAnimator()
      setBlurRadius(0, animated: false)
      if wasVisible && shouldAnimate {
        UIView.animate(withDuration: 0.22, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
          container.alpha = 0
          container.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
        } completion: { [weak self] _ in
          guard let self, !self.isShown else { return }
          self.barContainerView.isHidden = true
          self.barContainerView.transform = .identity
        }
      } else {
        container.alpha = 0
        container.isHidden = true
        container.transform = .identity
      }
      return
    }

    let nextWidth = targetBarWidth(for: value.titles, availableWidth: availableWidth)
    let targetCenterX = preferredCenterX ?? bounds.midX
    let itemsChanged = appliedTitles != value.titles || previousGroup != value.group
    let oldCenterX = currentBarCenterX ?? container.center.x
    let centerChanged = abs(oldCenterX - targetCenterX) > 1
    let nextProgress = min(max(0, value.collapseProgress), 1)
    let targetTransform = collapseTransform(for: nextProgress, topOffset: topOffset)
    let targetAlpha = collapseAlpha(for: nextProgress)
    let collapseChanged = abs(nextProgress - previousProgress) > 0.0005
      || (nextProgress > 0.0005 && abs(topOffset - previousTopOffset) > 0.5)

    isShown = true
    appliedCollapseProgress = nextProgress
    activeGroup = value.group
    tabBar.accessibilityIdentifier = "piliplus.topTabBar.\(value.group)"

    let selectClamped: ([UITabBarItem], Bool) -> Void = { items, animateSelection in
      guard !items.isEmpty else { return }
      let clamped = min(max(0, value.selected), items.count - 1)
      guard self.tabBar.selectedItem !== items[clamped] else { return }
      if animateSelection {
        UIView.animate(
          withDuration: 0.28,
          delay: 0,
          usingSpringWithDamping: 0.88,
          initialSpringVelocity: 0.2,
          options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
          self.tabBar.selectedItem = items[clamped]
          self.tabBar.layoutIfNeeded()
        }
      } else {
        self.tabBar.selectedItem = items[clamped]
      }
    }

    if !wasVisible {
      stopCollapseAnimator()
      setBlurRadius(collapseBlurRadius(for: nextProgress), animated: false)
      UIView.performWithoutAnimation {
        if itemsChanged || tabBar.items == nil {
          appliedTitles = value.titles
          let items = makeItems(for: value.titles)
          tabBar.setItems(items, animated: false)
          applyAppearance(accent: value.accentColor)
          selectClamped(items, false)
        } else if let items = tabBar.items {
          selectClamped(items, false)
        }
        applyBarGeometry(width: nextWidth, centerX: targetCenterX)
        container.transform = targetTransform
        container.isHidden = false
        tabBar.layoutIfNeeded()
      }
      container.isUserInteractionEnabled = nextProgress < 0.5
      tabBar.isUserInteractionEnabled = nextProgress < 0.5
      if shouldAnimate && targetAlpha > 0.01 {
        container.alpha = 0
        container.transform = targetTransform.scaledBy(x: 0.94, y: 0.94)
        UIView.animate(
          withDuration: 0.30,
          delay: 0,
          usingSpringWithDamping: 0.88,
          initialSpringVelocity: 0.15,
          options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
          container.alpha = targetAlpha
          container.transform = targetTransform
        }
      } else {
        container.alpha = targetAlpha
      }
      return
    }

    if itemsChanged {
      stopCollapseAnimator()
      setBlurRadius(collapseBlurRadius(for: nextProgress), animated: false)
      let oldWidth = currentBarWidth > 0 ? currentBarWidth : container.bounds.width
      let widthChanged = abs(oldWidth - nextWidth) > 1
      appliedTitles = value.titles
      let newItems = makeItems(for: value.titles)
      container.isHidden = false
      container.isUserInteractionEnabled = nextProgress < 0.5
      tabBar.isUserInteractionEnabled = nextProgress < 0.5

      if shouldAnimate && targetAlpha > 0.01 {
        if widthChanged || centerChanged {
          // Continuously glide and widen/narrow the single native Liquid Glass
          // capsule between Home and Dynamics inside the fixed full-width host.
          UIView.performWithoutAnimation {
            tabBar.setItems(newItems, animated: false)
            applyAppearance(accent: value.accentColor)
            selectClamped(newItems, false)
            tabBar.layoutIfNeeded()
          }
          UIView.animate(
            withDuration: 0.34,
            delay: 0,
            usingSpringWithDamping: 0.88,
            initialSpringVelocity: 0.15,
            options: [.beginFromCurrentState, .allowUserInteraction]
          ) {
            self.applyBarGeometry(width: nextWidth, centerX: targetCenterX)
            container.transform = targetTransform
            container.alpha = targetAlpha
            self.tabBar.layoutIfNeeded()
          }
        } else {
          // Same width & position: keep bounds fixed and only crossfade options.
          UIView.transition(
            with: tabBar,
            duration: 0.22,
            options: [.transitionCrossDissolve, .beginFromCurrentState, .allowUserInteraction]
          ) {
            self.tabBar.setItems(newItems, animated: false)
            self.applyAppearance(accent: value.accentColor)
            selectClamped(newItems, false)
            container.transform = targetTransform
            container.alpha = targetAlpha
            self.tabBar.layoutIfNeeded()
          }
        }
      } else {
        UIView.performWithoutAnimation {
          tabBar.setItems(newItems, animated: false)
          applyAppearance(accent: value.accentColor)
          selectClamped(newItems, false)
          applyBarGeometry(width: nextWidth, centerX: targetCenterX)
          container.transform = targetTransform
          container.alpha = targetAlpha
          tabBar.layoutIfNeeded()
        }
      }
      return
    }

    if let items = tabBar.items {
      selectClamped(items, shouldAnimate && nextProgress < 0.95)
    }
    if abs(currentBarWidth - nextWidth) > 0.5 || abs(container.center.x - targetCenterX) > 0.5 {
      if shouldAnimate {
        UIView.animate(
          withDuration: 0.28,
          delay: 0,
          usingSpringWithDamping: 0.88,
          initialSpringVelocity: 0.1,
          options: [.beginFromCurrentState, .allowUserInteraction]
        ) {
          self.applyBarGeometry(width: nextWidth, centerX: targetCenterX)
          self.tabBar.layoutIfNeeded()
        }
      } else {
        UIView.performWithoutAnimation {
          applyBarGeometry(width: nextWidth, centerX: targetCenterX)
          tabBar.layoutIfNeeded()
        }
      }
    }

    if collapseChanged {
      applyCollapseState(progress: nextProgress, topOffset: topOffset, animated: animated)
    } else if nextProgress < 0.0005 && (container.isHidden || (collapseAnimator == nil && container.alpha < 0.99)) {
      stopCollapseAnimator()
      setBlurRadius(0, animated: false)
      container.isHidden = false
      container.isUserInteractionEnabled = true
      tabBar.isUserInteractionEnabled = true
      container.transform = .identity
      container.alpha = 1
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard !appliedTitles.isEmpty, bounds.width > 1 else { return }
    let nextWidth = targetBarWidth(for: appliedTitles, availableWidth: currentAvailableWidth)
    applyBarGeometry(width: nextWidth, centerX: usesCustomCenterX ? currentBarCenterX : bounds.midX)
  }

  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    let container = barContainerView
    guard isShown, appliedCollapseProgress < 0.5, !container.isHidden, container.alpha > 0.05 else { return nil }
    let converted = convert(point, to: tabBar)
    let insetX = max(0, Self.horizontalBarMargin / 2 - 4)
    let activeRect = CGRect(
      x: insetX,
      y: -4,
      width: max(0, tabBar.bounds.width - insetX * 2),
      height: Self.platterHeight + 8
    )
    guard activeRect.contains(converted) else { return nil }
    return tabBar.hitTest(converted, with: event)
  }
}

@available(iOS 26.0, *)
final class NativePageNavigationController: UINavigationController {
  var onInteractionBlockChanged: ((Bool) -> Void)?
  private var modalOverlayVisible = false
  private var keyboardVisible = false
  private var keyboardObservers = [NSObjectProtocol]()
  private var interactionBlocked: Bool { modalOverlayVisible || keyboardVisible }
  var onHome: ((@escaping () -> Void) -> Void)?
  var onBack: ((@escaping () -> Void) -> Void)?
  var onPageAction: ((Int, String, @escaping () -> Void) -> Void)?
  var onCommentAction: ((Int, @escaping () -> Void) -> Void)?
  var onCommentVisibilityChange: ((Int, Bool) -> Void)?
  var onVisibilityChange: ((Bool, Bool, Bool, Bool) -> Void)?
  var onTopTabSelected: ((String, Int) -> Void)?
  var onTopTabReselected: ((String, Int) -> Void)?
  var onTopTabBarTopChange: ((CGFloat) -> Void)?
  var onTopChromeBottomChange: ((CGFloat) -> Void)?
  var onInnerPortraitTopMetricsChange: (([String: Double]) -> Void)?
  var onSearchTextChanged: ((Int, String) -> Void)?
  var onSearchSubmitted: ((Int, String) -> Void)?
  var onSearchCleared: ((Int) -> Void)?
  var onSearchUidTapped: ((Int) -> Void)?
  var onSearchBarTapped: ((Int) -> Void)?
  var onSearchBarBottomChange: ((CGFloat) -> Void)?

  private var canGoBack = false
  private var playerFullScreen = false
  private var actionsOwner = 0
  private var pageActions: [[String: Any]] = []
  private var pageBackOnly = true
  private var displayedBackOnly = false
  private var videoChrome: [String: Any]?
  private var videoNavigationEnabled = false
  private var backInFlight = false
  private var pendingActions = Set<String>()
  private var barsVisible = false
  private var backButtonVisible = false
  private var actionsVisible = false
  private var needsItemsUpdate = true
  private var homeToolsRequested = false
  private var homeToolsVisible = false
  private var renderedOwner = 0
  private var updatingBars = false
  private var commentOwner = 0
  private var commentRequested = false
  private var commentLabel = "发表评论"
  private var commentVisible = false
  private var renderedCommentOwner = 0
  private var commentInFlight = false
  private let flutterSurface = DuoFlutterSurfaceView()
  private var placementAnimator: UIViewPropertyAnimator?
  private var placementTarget: CGPoint?
  private var fullscreenRequestedVisible = false
  private var accentColor: UIColor = .tintColor
  private var onAccentColor: UIColor = .white
  private var isDarkAppearance = false
  private let topTabBarHost = DuoTopTabBarHost(frame: CGRect(x: 0, y: 12, width: 300, height: 44))
  private var topTabRequestedVisible = false
  private var topTabCollapseProgress: CGFloat = 0
  private var topTabGroup = ""
  private var topTabTitles: [String] = []
  private var topTabSelected = 0
  private var topTabLeadingInset: CGFloat = 0
  private var topTabTrailingInset: CGFloat = 0
  private var displayedDetailCommands: Bool?
  private var displayedGroupHeight: CGFloat = 0
  private let outerVideoButtons = DuoPassthroughStackView()
  private let navigationAnchor = DuoNavigationAnchorView(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
  private var outerButtonsVisible = false
  private var placementLink: CADisplayLink?
  private var lastPresentedAnchor: CGRect?
  private var lastVideoBottom: Double?
  private var trailingCommandTop: CGFloat?
  private var placedRailSide: DuoRailSide?
  private var itemCache: [String: (NSDictionary, Int, UIBarButtonItem)] = [:]
  private var navigationUpdateDepth = 0
  private var leadingSignature: [[ObjectIdentifier]] = []
  private var railTransition: DuoRailTransition?
  private var lastRailTransitionID = 0
  private var transitionViewport = CGSize.zero
  private var transitionDockY: CGFloat?
  private var transitionPlacementY: CGFloat?
  private var transitionHasFullscreen = false
  private var rootActionsOwner = 0
  private var rootActions: [[String: Any]] = []
  private static let stableCommandHostHeight: CGFloat = 352
  private let glassCommands = DuoGlassHost(frame: CGRect(x: 0, y: 0, width: 44, height: 352))
  private lazy var glassCommandHeight = glassCommands.heightAnchor.constraint(equalToConstant: Self.stableCommandHostHeight)
  private let publishDynamicButton = DuoGlassHost(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
  private let innerTopLeadingHost = DuoGlassHost(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
  private let innerTopTrailingHost = DuoGlassHost(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
  private let innerMineTrailingHost = DuoGlassHost(frame: CGRect(x: 0, y: 0, width: 220, height: 44))
  private let innerSearchHost = DuoGlassSearchHost(frame: CGRect(x: 0, y: 0, width: 220, height: 44))
  private let searchBarClipView = DuoPassThroughContainerView(frame: .zero)
  private let searchBarFadeMask = CAGradientLayer()
  private let searchBarHost = DuoGlassSearchBarHost(frame: CGRect(x: 0, y: 0, width: 320, height: 44))
  private var searchBarOwner = 0
  private var searchBarRequested = false
  private var searchBarVisible = false
  private var searchBarSlidingOut = false
  private var searchBarEditable = true
  private var searchBarText = ""
  private var searchBarHint = "搜索"
  private var searchBarShowUid = false
  private var searchBarPendingFocus = false
  private var searchBarPendingResign = false
  private let innerBottomBarHost = DuoGlassHost(frame: CGRect(x: 0, y: 0, width: 260, height: 44))
  private var cachedInnerGeo: (size: CGSize, geo: DuoInnerPortraitTopGeometry)?
  private var innerTopTrailingCollapseY: CGFloat = 12
  private var innerSearchCollapseY: CGFloat = 12
  private var statsHost: DuoGlassHost?
  private var statsItem: UIBarButtonItem?
  private var statsOwner = 0
  private lazy var anchorItem: UIBarButtonItem = {
    let item = UIBarButtonItem(customView: navigationAnchor)
    item.hidesSharedBackground = true
    item.sharesBackground = false
    item.accessibilityElementsHidden = true
    if #available(iOS 27.0, *) { item.isPaddingRemoved = true; item.visibilityPriority = .high }
    if #available(iOS 27.1, *) { item.axisBehavior = .verticalPreferred }
    return item
  }()

  func performNavigationUpdates(_ updates: () -> Void) {
    navigationUpdateDepth += 1
    updates()
    navigationUpdateDepth -= 1
    updateBars()
  }
  private var cachedCommentItem: (Int, String, UIBarButtonItem)?

  override func viewDidLoad() {
    super.viewDidLoad()
    keyboardObservers.append(NotificationCenter.default.addObserver(
      forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main) { [weak self] event in
      guard let self, let window = self.view.window,
        let frame = event.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
      let windowFrame = window.convert(frame, from: window.screen.coordinateSpace)
      let local = self.view.convert(windowFrame, from: window)
      self.setKeyboardVisible(self.view.bounds.intersection(local).height > 1)
    })
    keyboardObservers.append(NotificationCenter.default.addObserver(
      forName: UIResponder.keyboardDidHideNotification, object: nil, queue: .main) { [weak self] _ in
      self?.setKeyboardVisible(false)
    })
    navigationBar.isTranslucent = true
    toolbar.isTranslucent = true
    setNavigationBarHidden(true, animated: false)
    setToolbarHidden(true, animated: false)
    flutterSurface.isOpaque = false
    flutterSurface.backgroundColor = .clear
    flutterSurface.accessibilityIdentifier = "piliplus.page.surface"
    view.addSubview(flutterSurface)
    view.addSubview(topTabBarHost)
    topTabBarHost.install()
    topTabBarHost.isUserInteractionEnabled = false
    topTabBarHost.onSelect = { [weak self] group, index in
      guard let self, self.topTabGroup == group, !self.canGoBack, self.railTransition == nil,
        !self.interactionBlocked else { return }
      self.topTabSelected = index
      self.onTopTabSelected?(group, index)
    }
    topTabBarHost.onReselect = { [weak self] group, index in
      guard let self, self.topTabGroup == group, !self.canGoBack, self.railTransition == nil,
        !self.interactionBlocked else { return }
      self.onTopTabReselected?(group, index)
    }
    outerVideoButtons.isHidden = true
    outerVideoButtons.alpha = 1
    outerVideoButtons.axis = .vertical
    outerVideoButtons.alignment = .center
    outerVideoButtons.spacing = 12
    // Position the stack by its top edge. Removing the independent fullscreen
    // slot must not cancel/restart the shared group's return animation.
    outerVideoButtons.layer.anchorPoint = CGPoint(x: 0.5, y: 0)
    view.addSubview(outerVideoButtons)
    view.addSubview(publishDynamicButton)
    publishDynamicButton.install(inWindowRail: true)
    publishDynamicButton.isUserInteractionEnabled = false
    publishDynamicButton.model.onAction = { [weak self] id in self?.requestRootTool(id) }
    for host in [innerTopLeadingHost, innerTopTrailingHost, innerMineTrailingHost, innerBottomBarHost] {
      view.addSubview(host)
      host.install(inWindowRail: true)
      host.isUserInteractionEnabled = false
    }
    innerTopLeadingHost.model.onAction = { [weak self] id in
      guard let self else { return }
      if id == "back" { self.requestBack() }
      else if self.canGoBack { self.requestNavigationCommand(id) }
    }
    innerTopTrailingHost.model.onAction = { [weak self] id in
      guard let self else { return }
      if self.canGoBack { self.requestNavigationCommand(id) }
      else { self.requestRootTool(id) }
    }
    innerMineTrailingHost.model.onAction = { [weak self] id in
      self?.requestRootTool(id)
    }
    innerBottomBarHost.model.onAction = { [weak self] id in
      guard let self else { return }
      if id == "compose" {
        guard self.commentVisible, self.commentOwner != 0, !self.commentInFlight else { return }
        let owner = self.commentOwner
        self.commentInFlight = true
        self.onCommentAction?(owner) { [weak self] in
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self?.commentInFlight = false }
        }
      } else {
        self.requestNavigationCommand(id)
      }
    }
    view.addSubview(innerSearchHost)
    innerSearchHost.install()
    innerSearchHost.isUserInteractionEnabled = false
    innerSearchHost.model.onTap = { [weak self] in
      self?.requestRootTool("search")
    }
    searchBarClipView.backgroundColor = .clear
    searchBarClipView.clipsToBounds = false
    searchBarFadeMask.startPoint = CGPoint(x: 0, y: 0.5)
    searchBarFadeMask.endPoint = CGPoint(x: 1, y: 0.5)
    searchBarFadeMask.colors = [UIColor.black.cgColor, UIColor.black.cgColor, UIColor.clear.cgColor]
    view.addSubview(searchBarClipView)
    searchBarClipView.addSubview(searchBarHost)
    searchBarHost.install()
    searchBarHost.isHidden = true
    searchBarHost.isUserInteractionEnabled = false
    searchBarHost.model.onBack = { [weak self] in
      self?.requestSearchBack()
    }
    searchBarHost.model.onTextChanged = { [weak self] text in
      guard let self, self.searchBarVisible, self.searchBarOwner != 0 else { return }
      self.searchBarText = text
      self.onSearchTextChanged?(self.searchBarOwner, text)
    }
    searchBarHost.model.onSubmit = { [weak self] text in
      guard let self, self.searchBarVisible, self.searchBarOwner != 0 else { return }
      self.searchBarText = text
      self.onSearchSubmitted?(self.searchBarOwner, text)
    }
    searchBarHost.model.onClear = { [weak self] in
      guard let self, self.searchBarVisible, self.searchBarOwner != 0 else { return }
      self.searchBarText = ""
      self.onSearchCleared?(self.searchBarOwner)
    }
    searchBarHost.model.onUidTap = { [weak self] in
      guard let self, self.searchBarVisible, self.searchBarOwner != 0 else { return }
      self.onSearchUidTapped?(self.searchBarOwner)
    }
    searchBarHost.model.onTapReadOnly = { [weak self] in
      guard let self, self.searchBarVisible, self.searchBarOwner != 0 else { return }
      self.onSearchBarTapped?(self.searchBarOwner)
    }
    navigationAnchor.accessibilityIdentifier = "piliplus.navigation.anchor"
    navigationAnchor.alpha = 0
    navigationAnchor.isUserInteractionEnabled = false
    navigationAnchor.accessibilityElementsHidden = true
    navigationAnchor.widthAnchor.constraint(equalToConstant: 44).isActive = true
    navigationAnchor.heightAnchor.constraint(equalToConstant: 44).isActive = true
    navigationAnchor.geometryChanged = { [weak self] in self?.view.setNeedsLayout() }
    prepareSharedNavigationGroup()
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    updateBars()
  }

  func setAppearanceDark(_ dark: Bool) {
    guard isDarkAppearance != dark else { return }
    isDarkAppearance = dark
    if isViewLoaded {
      updateTopTabBar(animated: false)
      updateSearchBar(animated: false)
    }
  }

  func setAccentAppearance(accent: UIColor, onAccent: UIColor, dark: Bool) {
    accentColor = accent
    onAccentColor = onAccent
    isDarkAppearance = dark
    view.tintColor = accent
    navigationBar.tintColor = accent
    toolbar.tintColor = accent
    if let cached = cachedCommentItem, let host = cached.2.customView as? DuoGlassHost {
      var state = host.model.state
      if !state.commands.isEmpty {
        state.commands[0].tintColor = accent
        state.commands[0].color = onAccent
        host.model.update(state, animated: false)
      }
    }
    if publishDynamicButton.model.state.visible, !publishDynamicButton.model.state.commands.isEmpty {
      var state = publishDynamicButton.model.state
      state.commands[0].tintColor = accent
      state.commands[0].color = onAccent
      publishDynamicButton.model.update(state, animated: false)
    }
    if isViewLoaded {
      updateTopTabBar(animated: false)
      updateBars()
    }
  }

  func setTopTabBar(visible: Bool, group: String, titles: [String], selected: Int,
    leadingInset: CGFloat, trailingInset: CGFloat) {
    let clamped = titles.isEmpty ? 0 : min(max(0, selected), titles.count - 1)
    let changed = topTabRequestedVisible != visible
      || topTabGroup != group
      || topTabTitles != titles
      || topTabSelected != clamped
      || abs(topTabLeadingInset - leadingInset) > 0.5
      || abs(topTabTrailingInset - trailingInset) > 0.5
    if !visible || group != topTabGroup {
      topTabCollapseProgress = 0
    }
    topTabRequestedVisible = visible
    topTabGroup = group
    topTabTitles = titles
    topTabSelected = clamped
    topTabLeadingInset = leadingInset
    topTabTrailingInset = trailingInset
    if changed { needsItemsUpdate = true }
    guard navigationUpdateDepth == 0 else { return }
    if isViewLoaded {
      if isInnerPortrait {
        updateBars()
      } else {
        updateTopTabBar(animated: view.window != nil)
      }
    }
  }

  func setTopTabSelected(group: String, selected: Int) {
    guard topTabGroup == group, !topTabTitles.isEmpty else { return }
    let clamped = min(max(0, selected), topTabTitles.count - 1)
    guard clamped != topTabSelected else { return }
    topTabSelected = clamped
    needsItemsUpdate = true
    if isViewLoaded {
      if isInnerPortrait {
        updateBars()
      } else {
        updateTopTabBar(animated: view.window != nil)
      }
    }
  }

  func setTopTabBarCollapseProgress(_ progress: CGFloat, animated: Bool) {
    let clamped = min(max(0, progress), 1)
    guard abs(clamped - topTabCollapseProgress) > 0.0005 else { return }
    topTabCollapseProgress = clamped
    if isViewLoaded {
      if isInnerPortrait {
        updateBars()
      } else {
        updateTopTabBar(animated: animated && view.window != nil)
      }
    }
  }

  private func resolvedTopTabBarY() -> CGFloat {
    let screenBounds = view.window?.windowScene?.screen.bounds ?? view.bounds
    let isInnerDisplay = min(screenBounds.width, screenBounds.height) >= 600
    guard !isInnerDisplay else { return 12 }
    #if compiler(>=6.4)
      if #available(iOS 27.1, *) {
        if let camera = view.reservedRegions(kind: .occlusion).first(where: {
          let r = $0.frame
          return r.minY >= 8 && r.maxY <= 100 && r.height >= 16 && r.height <= 64 && r.width <= 120
        }) {
          return max(12, round(camera.frame.midY - DuoTopTabBarHost.platterHeight / 2))
        }
      }
    #endif
    return 28
  }

  private func updateTopTabBar(animated: Bool) {
    guard isViewLoaded else { return }
    let fullScreen = playerFullScreen || (videoChrome?["fullScreen"] as? Bool ?? false)
    let shows = hasVerticalBar && !interactionBlocked && !fullScreen
      && !canGoBack && railTransition == nil
      && topTabRequestedVisible && topTabTitles.count > 1
    let bounds = view.bounds
    let side = DuoRailSide.resolve(in: view) ?? .right
    let hostInsets = topViewController?.view.safeAreaInsets ?? .zero
    let rail = max(72, side == .left ? max(view.safeAreaInsets.left, hostInsets.left)
      : max(view.safeAreaInsets.right, hostInsets.right))
    let leftEdge = (side == .left ? rail : 12) + topTabLeadingInset
    let rightEdge = bounds.width - (side == .right ? rail : 12) - topTabTrailingInset
    let width = max(0, rightEdge - leftEdge)
    let topY = resolvedTopTabBarY()
    onTopTabBarTopChange?(topY)
    let targetFrame = CGRect(x: leftEdge, y: topY, width: width, height: topTabBarHost.preferredBarHeight)
    if topTabBarHost.frame != targetFrame {
      UIView.performWithoutAnimation {
        topTabBarHost.frame = targetFrame
      }
    }
    let effectiveProgress: CGFloat = shows ? topTabCollapseProgress : 0
    let interactive = shows && effectiveProgress < 0.5
    topTabBarHost.isUserInteractionEnabled = interactive
    topTabBarHost.accessibilityElementsHidden = !interactive
    let state = DuoTopTabBarState(
      visible: shows,
      collapseProgress: effectiveProgress,
      group: topTabGroup,
      titles: topTabTitles,
      selected: topTabSelected,
      accentColor: accentColor,
      dark: isDarkAppearance)
    topTabBarHost.update(state, topOffset: topY, animated: animated && view.window != nil && !fullScreen)
    if shows {
      view.insertSubview(topTabBarHost, belowSubview: outerVideoButtons)
    }
  }

  func setKeyboardVisible(_ visible: Bool) {
    guard keyboardVisible != visible else { return }
    keyboardVisible = visible
    needsItemsUpdate = true
    onInteractionBlockChanged?(interactionBlocked)
    updateBars()
  }

  func setModalOverlayVisible(_ visible: Bool) {
    guard modalOverlayVisible != visible else { return }
    modalOverlayVisible = visible
    needsItemsUpdate = true
    onInteractionBlockChanged?(interactionBlocked)
    updateBars()
  }

  func setSearchBar(
    visible: Bool,
    owner: Int,
    editable: Bool,
    text: String,
    hint: String,
    showUid: Bool,
    focusRequest: Bool,
    resignRequest: Bool
  ) {
    searchBarRequested = visible
    searchBarOwner = visible ? owner : 0
    searchBarEditable = editable
    searchBarText = text
    searchBarHint = hint.isEmpty ? "搜索" : hint
    searchBarShowUid = showUid
    if focusRequest { searchBarPendingFocus = true }
    if resignRequest { searchBarPendingResign = true }
    if isViewLoaded {
      updateSearchBar(animated: view.window != nil)
    }
  }

  private func resolvedSearchBarLayout(in bounds: CGRect) -> (frame: CGRect, showsBack: Bool) {
    if isInnerPortrait {
      let geo = resolvedInnerPortraitGeometry()
      var rowY = geo.rowY
      var rightLimit = geo.statusLeft - 10
      let rawBand = CGRect(x: 14, y: rowY, width: max(120, rightLimit - 14), height: 44)
      let dodged = geo.avoidIslands(rect: rawBand, minX: 14, maxX: rightLimit)
      if dodged.minY > rowY + 4 {
        rowY = dodged.minY
        rightLimit = bounds.width - 14
      }
      return (CGRect(x: 14, y: rowY, width: max(120, rightLimit - 14), height: 44), canGoBack)
    } else {
      let side = DuoRailSide.resolve(in: view) ?? .right
      let hostInsets = topViewController?.view.safeAreaInsets ?? .zero
      let rail = max(72, side == .left ? max(view.safeAreaInsets.left, hostInsets.left)
        : max(view.safeAreaInsets.right, hostInsets.right))
      let leftEdge: CGFloat = side == .left ? rail : 12
      let rightEdge: CGFloat = bounds.width - (side == .right ? rail : 12)
      let topY = resolvedTopTabBarY()
      return (CGRect(x: leftEdge, y: topY, width: max(120, rightEdge - leftEdge), height: 44), false)
    }
  }

  private func updateSearchBar(animated: Bool) {
    guard isViewLoaded else { return }
    let fullScreen = playerFullScreen || (videoChrome?["fullScreen"] as? Bool ?? false)
    let supportsChrome = hasVerticalBar || isInnerPortrait
    let bounds = view.bounds
    // Always publish the exact search bar bottom for the current posture/orientation
    // even while hidden, so entering /search or /searchResult starts with exact
    // topClearance on Frame 1 with zero vertical layout jump.
    if supportsChrome && bounds.width > 1 && bounds.height > 1 {
      onSearchBarBottomChange?(resolvedSearchBarLayout(in: bounds).frame.maxY)
    }
    let slidingOut = railTransition?.active == true && railTransition?.searchSlideOut == true
    // Exempt the native search bar from keyboardVisible blocking so typing
    // keeps the glass search field interactive. While sliding out with a
    // popping search page, keep it mounted until the route finishes exiting.
    let shows = searchBarRequested && searchBarOwner != 0 && supportsChrome
      && !modalOverlayVisible && !fullScreen && (slidingOut || !returningToRoot)
    guard shows, bounds.width > 1, bounds.height > 1 else {
      let wasVisible = searchBarVisible
      let wasSlidingOut = searchBarSlidingOut
      searchBarVisible = false
      searchBarSlidingOut = false
      searchBarPendingFocus = false
      searchBarPendingResign = false
      searchBarHost.isUserInteractionEnabled = false
      searchBarClipView.clipsToBounds = false
      searchBarClipView.layer.mask = nil
      let animateHide = animated && wasVisible && !wasSlidingOut
      searchBarHost.update(
        visible: false,
        editable: searchBarEditable,
        showsBack: false,
        text: searchBarText,
        hint: searchBarHint,
        showUid: searchBarShowUid,
        enabled: false,
        accentColor: accentColor,
        onAccentColor: onAccentColor,
        focusRequest: false,
        resignRequest: true,
        animated: animateHide)
      if !animateHide {
        UIView.performWithoutAnimation {
          searchBarHost.transform = .identity
          searchBarHost.alpha = 1
          searchBarHost.isHidden = true
        }
      } else {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) { [weak self] in
          guard let self, !self.searchBarVisible else { return }
          self.searchBarHost.transform = .identity
          self.searchBarHost.alpha = 1
          self.searchBarHost.isHidden = true
        }
      }
      return
    }

    let layout = resolvedSearchBarLayout(in: bounds)
    let frame = layout.frame
    // Keep the search bar's back button stable while it slides out with the
    // popping page, even after canGoBack flips to false for the destination.
    let showsBack = slidingOut ? searchBarHost.model.showsBack : layout.showsBack

    let clipFrame: CGRect
    var fadeTrailingEdge = false
    if slidingOut && hasVerticalBar {
      let side = DuoRailSide.resolve(in: view) ?? .right
      let hostInsets = topViewController?.view.safeAreaInsets ?? .zero
      let rail = max(72, side == .left ? max(view.safeAreaInsets.left, hostInsets.left)
        : max(view.safeAreaInsets.right, hostInsets.right))
      clipFrame = side == .right
        ? CGRect(x: 0, y: 0, width: max(0, bounds.width - rail), height: bounds.height)
        : CGRect(x: rail, y: 0, width: max(0, bounds.width - rail), height: bounds.height)
      fadeTrailingEdge = side == .right && clipFrame.width > 32
    } else if slidingOut && isInnerPortrait {
      let geo = resolvedInnerPortraitGeometry()
      let inStatusRow = frame.minY < geo.rowY + 6
      let maxX = inStatusRow ? max(0, geo.statusLeft - 4) : bounds.width
      clipFrame = CGRect(x: 0, y: 0, width: maxX, height: bounds.height)
      fadeTrailingEdge = inStatusRow && clipFrame.width > 32
    } else {
      clipFrame = bounds
    }
    let localFrame = frame.offsetBy(dx: -clipFrame.minX, dy: -clipFrame.minY)
    let slideOffset: CGFloat = slidingOut ? (railTransition?.slideOffset ?? 0) : 0
    let targetTransform = slidingOut
      ? CGAffineTransform(translationX: round(slideOffset * bounds.width), y: 0)
      : .identity

    let interactive = railTransition == nil && !modalOverlayVisible && !slidingOut
    let resignNow = searchBarPendingResign || (railTransition?.active == true) || slidingOut
    // Preserve pending autoFocus until route transition finishes so entering
    // /search reliably focuses the native UITextField on arrival.
    let focusNow = interactive && !resignNow && searchBarPendingFocus
    if focusNow { searchBarPendingFocus = false }
    if searchBarPendingResign { searchBarPendingResign = false }
    searchBarVisible = true
    searchBarSlidingOut = slidingOut
    if searchBarHost.isHidden { searchBarHost.isHidden = false }
    UIView.performWithoutAnimation {
      if searchBarClipView.frame != clipFrame {
        searchBarClipView.frame = clipFrame
      }
      searchBarClipView.clipsToBounds = slidingOut
      if fadeTrailingEdge {
        let fadeWidth: CGFloat = 24
        let fadeStart = max(0, (clipFrame.width - fadeWidth) / clipFrame.width)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        searchBarFadeMask.frame = searchBarClipView.bounds
        searchBarFadeMask.locations = [0, NSNumber(value: Double(fadeStart)), 1]
        CATransaction.commit()
        if searchBarClipView.layer.mask !== searchBarFadeMask {
          searchBarClipView.layer.mask = searchBarFadeMask
        }
      } else if searchBarClipView.layer.mask != nil {
        searchBarClipView.layer.mask = nil
      }
      let targetBounds = CGRect(origin: .zero, size: localFrame.size)
      let targetCenter = CGPoint(x: localFrame.midX, y: localFrame.midY)
      if searchBarHost.bounds != targetBounds {
        searchBarHost.bounds = targetBounds
      }
      if searchBarHost.center != targetCenter {
        searchBarHost.center = targetCenter
      }
      searchBarHost.transform = targetTransform
      searchBarHost.alpha = 1
    }
    searchBarHost.isUserInteractionEnabled = interactive
    searchBarHost.update(
      visible: true,
      editable: searchBarEditable,
      showsBack: showsBack,
      text: searchBarText,
      hint: searchBarHint,
      showUid: searchBarShowUid,
      enabled: interactive,
      accentColor: accentColor,
      onAccentColor: onAccentColor,
      focusRequest: focusNow,
      resignRequest: resignNow,
      animated: animated && !slidingOut)
    if slidingOut && hasVerticalBar {
      view.insertSubview(searchBarClipView, belowSubview: outerVideoButtons)
    } else {
      view.bringSubviewToFront(searchBarClipView)
    }
    onSearchBarBottomChange?(frame.maxY)
  }

  private func requestSearchBack() {
    guard canGoBack, railTransition == nil, !modalOverlayVisible, !backInFlight else { return }
    searchBarHost.resignFocus()
    backInFlight = true
    onBack? { [weak self] in
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
        self?.backInFlight = false
      }
    }
  }

  func setCommentAction(owner: Int, visible: Bool, label: String) {
    if commentOwner != owner || commentRequested != visible || commentLabel != label {
      needsItemsUpdate = true
    }
    commentOwner = owner
    commentRequested = visible
    commentLabel = label
    updateBars()
  }

  func setPageState(canGoBack: Bool, fullScreen: Bool) {
    self.canGoBack = canGoBack
    playerFullScreen = fullScreen
    updateBars()
  }

  func setPageActions(owner: Int, items: [[String: Any]], video: [String: Any]? = nil,
    homeTools: Bool = false, canGoBack: Bool? = nil, backOnly: Bool = true) {
    // A non-video page cannot acquire Home from an absent or stale flag.
    let backOnly = backOnly || video == nil
    if pageBackOnly != backOnly { needsItemsUpdate = true }
    pageBackOnly = backOnly
    if actionsOwner != owner || homeToolsRequested != homeTools ||
      !NSArray(array: pageActions).isEqual(to: items) { needsItemsUpdate = true }
    if let canGoBack { self.canGoBack = canGoBack }
    actionsOwner = owner
    if homeTools {
      rootActionsOwner = owner
      rootActions = items.filter { $0["hidden"] as? Bool != true }
    }
    pageActions = items
    videoChrome = video
    homeToolsRequested = homeTools
    updateBars()
  }

  private var hasVerticalBar: Bool { DuoRailSide.resolve(in: view) != nil }
  private var isInnerPortrait: Bool {
    guard let screen = view.window?.windowScene?.screen else { return false }
    let isInner = min(screen.bounds.width, screen.bounds.height) >= 600
    return isInner && !hasVerticalBar && view.bounds.height > view.bounds.width
  }

  private func resolvedInnerPortraitGeometry() -> DuoInnerPortraitTopGeometry {
    let statusHidden = view.window?.windowScene?.statusBarManager?.isStatusBarHidden ?? false
    if statusHidden, let cached = cachedInnerGeo,
      abs(cached.size.width - view.bounds.width) < 1,
      abs(cached.size.height - view.bounds.height) < 1 {
      return cached.geo
    }
    let geo = DuoInnerPortraitTopGeometry.resolve(in: view)
    if !statusHidden && view.bounds.width > 1 && view.bounds.height > 1 {
      cachedInnerGeo = (view.bounds.size, geo)
    }
    return geo
  }

  private func bottomHorizontalTabBarFrame(in bounds: CGRect) -> CGRect {
    let safeBottom = view.window?.safeAreaInsets.bottom ?? view.safeAreaInsets.bottom
    let defaultHeight: CGFloat = 62
    let defaultY = bounds.maxY - max(22, safeBottom + 4) - defaultHeight
    guard let tabs = viewControllers.first as? UITabBarController else {
      let w: CGFloat = 276
      return CGRect(x: round((bounds.width - w) / 2), y: defaultY, width: w, height: defaultHeight)
    }
    let tabBar = tabs.tabBar
    let barRect = tabBar.convert(tabBar.bounds, to: view)
    let count = max(2, tabBar.items?.count ?? 3)
    var pillWidth = min(bounds.width - 140, CGFloat(count) * 90 + 16)
    var pillY = barRect.height > 20 ? barRect.minY : defaultY
    var pillH = barRect.height > 20 ? barRect.height : defaultHeight
    // Inspect subviews to locate the actual floating Liquid Glass tab platter
    // when UITabBar itself spans the full width of the screen.
    for sub in tabBar.subviews {
      let converted = sub.convert(sub.bounds, to: view)
      if converted.width > 120 && converted.width < bounds.width - 60 && converted.height >= 44 && converted.height <= 90 {
        pillWidth = converted.width
        pillY = converted.minY
        pillH = converted.height
        break
      }
    }
    let pillX = round((bounds.width - pillWidth) / 2)
    return CGRect(x: pillX, y: pillY, width: pillWidth, height: pillH)
  }

  private func setGlassHost(_ host: DuoGlassHost, visible: Bool, state: DuoGlassState, animated: Bool) {
    host.isUserInteractionEnabled = visible && railTransition == nil
    var target = state
    target.visible = visible
    if !visible { target.blurRadius = 0 }
    host.model.update(target, animated: animated)
  }

  private func hideInnerPortraitChrome(animated: Bool = false) {
    for host in [innerTopLeadingHost, innerTopTrailingHost, innerMineTrailingHost, innerBottomBarHost] {
      host.transform = .identity
      host.alpha = 1
      setGlassHost(host, visible: false, state: host.model.state, animated: animated)
    }
    innerSearchHost.isUserInteractionEnabled = false
    innerSearchHost.transform = .identity
    innerSearchHost.alpha = 1
    innerSearchHost.update(visible: false, placeholder: innerSearchHost.model.placeholder,
      blurRadius: 0, animated: animated)
  }

  private func applyInnerTopCollapse(
    progress: CGFloat,
    searchRect: CGRect?,
    trailingRect: CGRect?,
    collapseRow1: Bool,
    animated: Bool
  ) {
    let p = collapseRow1 ? min(max(0, progress), 1) : 0
    let reduceMotion = UIAccessibility.isReduceMotionEnabled
    let blur: CGFloat = (!UIAccessibility.isReduceTransparencyEnabled && p > 0.005) ? p * 12 : 0
    let alpha: CGFloat
    if reduceMotion { alpha = 1 - p }
    else if p <= 0.16 { alpha = 1 }
    else if p >= 0.90 { alpha = 0 }
    else { alpha = 1 - (p - 0.16) / 0.74 }

    let applyTransform: (UIView, CGRect) -> Void = { target, rect in
      let travel = rect.minY + rect.height + 6
      let transform = (reduceMotion || p <= 0.0001)
        ? CGAffineTransform.identity
        : CGAffineTransform(translationX: 0, y: -travel * p)
      if animated && !reduceMotion {
        UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.90,
          initialSpringVelocity: 0.1, options: [.beginFromCurrentState, .allowUserInteraction]) {
          target.transform = transform
          target.alpha = alpha
        }
      } else {
        target.transform = transform
        target.alpha = alpha
      }
    }

    if let searchRect {
      applyTransform(innerSearchHost, searchRect)
      innerSearchHost.update(visible: true, placeholder: innerSearchHost.model.placeholder,
        blurRadius: blur, animated: animated)
      innerSearchHost.isUserInteractionEnabled = p < 0.5
    }
    if let trailingRect, collapseRow1 {
      applyTransform(innerTopTrailingHost, trailingRect)
      var st = innerTopTrailingHost.model.state
      st.blurRadius = blur
      innerTopTrailingHost.model.update(st, animated: animated)
      innerTopTrailingHost.isUserInteractionEnabled = p < 0.5
    } else if trailingRect != nil {
      innerTopTrailingHost.transform = .identity
      innerTopTrailingHost.alpha = 1
    }
  }

  private func updateInnerPortraitChrome(
    visible: Bool,
    showsBack: Bool,
    showsHome: Bool,
    showsComment: Bool,
    topIndependentActions: [[String: Any]],
    toolbarActions: [[String: Any]],
    animated: Bool
  ) {
    let bounds = view.bounds
    guard visible, bounds.width > 1, bounds.height > 1 else {
      hideInnerPortraitChrome(animated: false)
      topTabBarHost.update(
        DuoTopTabBarState(visible: false, group: topTabGroup, titles: topTabTitles,
          selected: topTabSelected, accentColor: accentColor, dark: isDarkAppearance),
        topOffset: 12, animated: false)
      topTabBarHost.isUserInteractionEnabled = false
      return
    }

    let geo = resolvedInnerPortraitGeometry()
    let fullScreen = playerFullScreen || (videoChrome?["fullScreen"] as? Bool ?? false)
    let anim = animated && view.window != nil && !fullScreen

    // 1. Detail top-left Back button (<)
    var detailLeadingInset: CGFloat = 14
    if showsBack && canGoBack {
      var backCommands = [DuoGlassAction(id: "back", symbol: "chevron.backward", title: "返回")]
      if !pageBackOnly {
        let homeAction = pageActions.first { $0["id"] as? String == "home" }
        backCommands.append(DuoGlassAction(id: "home", symbol: "house", title: "返回主页",
          enabled: homeAction?["enabled"] as? Bool ?? true))
      }
      let w = backCommands.reduce(CGFloat.zero) { $0 + $1.horizontalWidth }
      let raw = CGRect(x: 14, y: geo.rowY, width: w, height: 44)
      let placed = geo.avoidIslands(rect: raw, minX: 12, maxX: geo.statusLeft - 10)
      detailLeadingInset = placed.maxX + 10
      UIView.performWithoutAnimation {
        innerTopLeadingHost.transform = .identity
        innerTopLeadingHost.alpha = 1
        innerTopLeadingHost.frame = placed
      }
      setGlassHost(
        innerTopLeadingHost,
        visible: true,
        state: DuoGlassState(commands: backCommands, visible: true, enabled: railTransition == nil,
          standalone: true, horizontal: true),
        animated: anim)
      view.bringSubviewToFront(innerTopLeadingHost)
    } else {
      setGlassHost(innerTopLeadingHost, visible: false, state: innerTopLeadingHost.model.state, animated: anim)
    }

    // 2. Top-right trailing glass controls + Search Pill + Top Tab Bar
    var chromeBottom: CGFloat = geo.rowY + 44
    var showSearch = false
    var searchPlaceholder = innerSearchHost.model.placeholder
    var searchRect: CGRect?
    var trailingRect: CGRect?
    var showMineTrailing = false
    var showInnerPublish = false
    var detailTrailingInset: CGFloat = max(14, bounds.width - geo.statusLeft + 10)
    let collapseRow1 = false

    if showsHome && !canGoBack {
      if topTabRequestedVisible && topTabGroup == "home" {
        // HOME inner portrait (single unified top row):
        // [Liquid Glass Search Box] [Native Liquid Glass UITabBar] [Notification Button] [Status Icons]
        // Automatically drops cleanly below an expanded Dynamic Island if horizontal space is blocked.
        let searchDesc = rootActions.first { ($0["id"] as? String) == "search" }
        let notifDesc = rootActions.first { ($0["id"] as? String) == "notifications" }
        searchPlaceholder = (searchDesc?["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "搜索"

        var rowY = geo.rowY
        var rightLimit = geo.statusLeft - 10
        let rawRowBand = CGRect(x: 14, y: rowY, width: max(120, rightLimit - 14), height: 44)
        let dodgedRow = geo.avoidIslands(rect: rawRowBand, minX: 14, maxX: rightLimit)
        if dodgedRow.minY > rowY + 4 {
          rowY = dodgedRow.minY
          rightLimit = bounds.width - 14
        }

        var nextRight = rightLimit
        if let notifDesc {
          let notifAction = glassAction(notifDesc)
          let placedNotif = CGRect(x: nextRight - 44, y: rowY, width: 44, height: 44)
          trailingRect = placedNotif
          nextRight = placedNotif.minX - 8
          UIView.performWithoutAnimation {
            innerTopTrailingHost.transform = .identity
            innerTopTrailingHost.alpha = 1
            innerTopTrailingHost.frame = placedNotif
          }
          setGlassHost(
            innerTopTrailingHost,
            visible: true,
            state: DuoGlassState(commands: [notifAction], visible: true, enabled: railTransition == nil,
              standalone: true, horizontal: true),
            animated: anim)
          view.bringSubviewToFront(innerTopTrailingHost)
        } else {
          setGlassHost(innerTopTrailingHost, visible: false, state: innerTopTrailingHost.model.state, animated: anim)
        }

        let hasTabs = topTabTitles.count > 1
        let minSearchWidth: CGFloat = searchDesc != nil ? 116 : 0
        let totalLeftSpan = max(0, nextRight - 14)
        let desiredTabWidth: CGFloat = hasTabs
          ? min(max(220, totalLeftSpan - (searchDesc != nil ? minSearchWidth + 8 : 0)),
                CGFloat(topTabTitles.count) * 52 + 12)
          : 0

        if hasTabs {
          let tabLeft = nextRight - desiredTabWidth
          let tabY = rowY + 2
          let hostFrame = CGRect(x: 0, y: tabY, width: bounds.width, height: topTabBarHost.preferredBarHeight)
          if topTabBarHost.frame != hostFrame {
            UIView.performWithoutAnimation { topTabBarHost.frame = hostFrame }
          }
          let centerX = round(tabLeft + desiredTabWidth / 2)
          onTopTabBarTopChange?(tabY)
          topTabBarHost.isUserInteractionEnabled = true
          topTabBarHost.accessibilityElementsHidden = false
          topTabBarHost.update(
            DuoTopTabBarState(
              visible: true,
              collapseProgress: 0,
              group: topTabGroup,
              titles: topTabTitles,
              selected: topTabSelected,
              accentColor: accentColor,
              dark: isDarkAppearance),
            topOffset: tabY,
            preferredCenterX: centerX,
            availableWidth: desiredTabWidth,
            animated: anim)
          view.bringSubviewToFront(topTabBarHost)
          nextRight = tabLeft - 8
        } else {
          topTabBarHost.update(
            DuoTopTabBarState(visible: false, group: topTabGroup, titles: topTabTitles,
              selected: topTabSelected, accentColor: accentColor, dark: isDarkAppearance),
            topOffset: rowY, animated: anim)
          topTabBarHost.isUserInteractionEnabled = false
        }

        if searchDesc != nil {
          let searchWidth = max(84, nextRight - 14)
          let placedSearch = CGRect(x: 14, y: rowY, width: searchWidth, height: 44)
          searchRect = placedSearch
          showSearch = true
          UIView.performWithoutAnimation {
            innerSearchHost.transform = .identity
            innerSearchHost.alpha = 1
            innerSearchHost.frame = placedSearch
          }
          view.bringSubviewToFront(innerSearchHost)
        }

        chromeBottom = rowY + 44
      } else if topTabRequestedVisible && topTabGroup == "dynamics" {
        // DYNAMICS inner portrait:
        // Native Liquid Glass UITabBar dead-centered horizontally on screen;
        // green '+' restored beside the bottom native UITabBar.
        setGlassHost(innerTopTrailingHost, visible: false, state: innerTopTrailingHost.model.state, animated: anim)

        if let publishDesc = rootActions.first(where: { ($0["id"] as? String) == "publishDynamic" }) {
          showInnerPublish = true
          let bottomTabFrame = bottomHorizontalTabBarFrame(in: bounds)
          let btnSize: CGFloat = 44
          let x = min(bounds.maxX - 16 - btnSize, bottomTabFrame.maxX + 14)
          let y = round(bottomTabFrame.midY - btnSize / 2)
          UIView.performWithoutAnimation {
            publishDynamicButton.transform = .identity
            publishDynamicButton.alpha = 1
            publishDynamicButton.frame = CGRect(x: x, y: y, width: btnSize, height: btnSize)
          }
          setGlassHost(
            publishDynamicButton,
            visible: true,
            state: DuoGlassState(commands: [glassAction(publishDesc)], visible: true,
              enabled: railTransition == nil, standalone: true, horizontal: true),
            animated: anim)
          view.bringSubviewToFront(publishDynamicButton)
        }

        let leftEdge = 12 + topTabLeadingInset
        let rightLimit = geo.statusLeft - 10 - topTabTrailingInset
        let desiredTabWidth = min(max(220, rightLimit - leftEdge), CGFloat(topTabTitles.count) * 54 + 12)
        // Center on full screen width, clamping only if colliding with status corner or left edge.
        let centeredX = round((bounds.width - desiredTabWidth) / 2)
        let clampedX = max(leftEdge, min(centeredX, rightLimit - desiredTabWidth))
        let rawTabRect = CGRect(
          x: clampedX,
          y: geo.rowY + 2,
          width: desiredTabWidth,
          height: DuoTopTabBarHost.platterHeight)
        let dodgedTab = geo.avoidIslands(rect: rawTabRect, minX: leftEdge, maxX: rightLimit)
        let hostFrame = CGRect(x: 0, y: dodgedTab.minY, width: bounds.width, height: topTabBarHost.preferredBarHeight)
        if topTabBarHost.frame != hostFrame {
          UIView.performWithoutAnimation { topTabBarHost.frame = hostFrame }
        }
        onTopTabBarTopChange?(dodgedTab.minY)
        topTabBarHost.isUserInteractionEnabled = topTabTitles.count > 1
        topTabBarHost.accessibilityElementsHidden = !(topTabTitles.count > 1)
        topTabBarHost.update(
          DuoTopTabBarState(
            visible: topTabTitles.count > 1,
            collapseProgress: 0,
            group: topTabGroup,
            titles: topTabTitles,
            selected: topTabSelected,
            accentColor: accentColor,
            dark: isDarkAppearance),
          topOffset: dodgedTab.minY,
          preferredCenterX: round(dodgedTab.midX),
          availableWidth: dodgedTab.width,
          animated: anim)
        if topTabTitles.count > 1 { view.bringSubviewToFront(topTabBarHost) }
        chromeBottom = max(geo.rowY + 44, dodgedTab.maxY)
      } else {
        // MINE inner portrait:
        // Dedicated innerMineTrailingHost prevents Mine's 5-button group from
        // morphing into Dynamics's top bar or Home's mail button on tab switch.
        topTabBarHost.update(
          DuoTopTabBarState(visible: false, group: topTabGroup, titles: topTabTitles,
            selected: topTabSelected, accentColor: accentColor, dark: isDarkAppearance),
          topOffset: geo.rowY, animated: anim)
        topTabBarHost.isUserInteractionEnabled = false
        setGlassHost(innerTopTrailingHost, visible: false, state: innerTopTrailingHost.model.state, animated: anim)
        let mineActions = rootActions.filter { ($0["id"] as? String) != "publishDynamic" }.map(glassAction)
        if !mineActions.isEmpty {
          showMineTrailing = true
          let totalW = mineActions.reduce(CGFloat.zero) { $0 + $1.horizontalWidth }
          let raw = CGRect(x: max(14, geo.statusLeft - 10 - totalW), y: geo.rowY, width: totalW, height: 44)
          let placed = geo.avoidIslands(rect: raw, minX: 14, maxX: geo.statusLeft - 10)
          UIView.performWithoutAnimation {
            innerMineTrailingHost.transform = .identity
            innerMineTrailingHost.alpha = 1
            innerMineTrailingHost.frame = placed
          }
          setGlassHost(
            innerMineTrailingHost,
            visible: true,
            state: DuoGlassState(commands: mineActions, visible: true,
              enabled: railTransition == nil, standalone: true, horizontal: true),
            animated: anim)
          view.bringSubviewToFront(innerMineTrailingHost)
          chromeBottom = placed.maxY
        }
      }
    } else {
      // DETAIL PAGE inner portrait: topTabBar hidden; topIndependent actions in horizontal glass capsule
      // immediately left of status icons, dodging Dynamic Island.
      topTabBarHost.update(
        DuoTopTabBarState(visible: false, group: topTabGroup, titles: topTabTitles,
          selected: topTabSelected, accentColor: accentColor, dark: isDarkAppearance),
        topOffset: geo.rowY, animated: anim)
      topTabBarHost.isUserInteractionEnabled = false
      let extras = topIndependentActions.map(glassAction)
      if !extras.isEmpty && canGoBack && !returningToRoot {
        let totalW = extras.reduce(CGFloat.zero) { $0 + $1.horizontalWidth }
        let raw = CGRect(x: max(70, geo.statusLeft - 10 - totalW), y: geo.rowY, width: totalW, height: 44)
        let placed = geo.avoidIslands(rect: raw, minX: 70, maxX: geo.statusLeft - 10)
        trailingRect = placed
        detailTrailingInset = max(detailTrailingInset, bounds.width - placed.minX + 10)
        UIView.performWithoutAnimation {
          innerTopTrailingHost.transform = .identity
          innerTopTrailingHost.alpha = 1
          innerTopTrailingHost.frame = placed
        }
        setGlassHost(
          innerTopTrailingHost,
          visible: true,
          state: DuoGlassState(commands: extras, visible: true, enabled: railTransition == nil,
            standalone: true, horizontal: true),
          animated: anim)
        view.bringSubviewToFront(innerTopTrailingHost)
        chromeBottom = max(chromeBottom, placed.maxY)
      } else {
        setGlassHost(innerTopTrailingHost, visible: false, state: innerTopTrailingHost.model.state, animated: anim)
      }
    }

    if !showMineTrailing {
      setGlassHost(innerMineTrailingHost, visible: false, state: innerMineTrailingHost.model.state, animated: anim)
    }
    if !showInnerPublish {
      hidePublishDynamic()
    }

    if !showSearch {
      innerSearchHost.isUserInteractionEnabled = false
      innerSearchHost.transform = .identity
      innerSearchHost.alpha = 1
      innerSearchHost.update(visible: false, placeholder: searchPlaceholder,
        blurRadius: 0, animated: anim)
    } else {
      innerSearchHost.transform = .identity
      innerSearchHost.alpha = 1
      innerSearchHost.isUserInteractionEnabled = railTransition == nil
      innerSearchHost.update(visible: true, placeholder: searchPlaceholder,
        blurRadius: 0, animated: anim)
      if trailingRect != nil {
        innerTopTrailingHost.transform = .identity
        innerTopTrailingHost.alpha = 1
        innerTopTrailingHost.isUserInteractionEnabled = railTransition == nil
      }
    }

    onTopChromeBottomChange?(chromeBottom)
    onInnerPortraitTopMetricsChange?([
      "rowY": Double(geo.rowY),
      "chromeBottom": Double(chromeBottom),
      "statusRightInset": Double(max(0, bounds.width - geo.statusLeft + 10)),
      "detailLeadingInset": Double(detailLeadingInset),
      "detailTrailingInset": Double(detailTrailingInset),
    ])

    // 3. Bottom floating horizontal glass bar for detail pages:
    // [stats pill] [compose (resident)] [scrollToTop (right of compose)]
    // Anchor frame X and width on the resident controls (+ reserved scrollToTop
    // slot) so toggling scrollToTop never shifts the stats pill or compose button.
    if canGoBack && !returningToRoot {
      let visibleToolbar = toolbarActions.filter { ($0["hidden"] as? Bool) != true }
      let groupedDescs = visibleToolbar.filter {
        $0["count"] != nil || ["like", "favorite", "comment", "repost", "share"].contains($0["id"] as? String ?? "")
      }
      let groupedIDs = Set(groupedDescs.compactMap { $0["id"] as? String })
      let independentDescs = visibleToolbar.filter { !groupedIDs.contains($0["id"] as? String ?? "") }
      let groupedActions = groupedDescs.map(glassAction)
      var bottomExtras = [DuoGlassAction]()
      if showsComment {
        bottomExtras.append(glassAction(["id": "compose", "title": commentLabel]))
      }
      bottomExtras.append(contentsOf: independentDescs.map(glassAction))
      let hasAnyBottomControls = !groupedActions.isEmpty || !bottomExtras.isEmpty
      if hasAnyBottomControls {
        let state = DuoGlassState(
          commands: groupedActions,
          topExtras: bottomExtras,
          visible: true,
          enabled: railTransition == nil,
          horizontal: true)
        innerBottomBarHost.model.update(state, animated: anim)
        let currentSize = innerBottomBarHost.intrinsicContentSize
        let groupedWidth = groupedActions.reduce(CGFloat.zero) { $0 + $1.horizontalWidth }
        let composeWidth: CGFloat = showsComment ? 44 : 0
        let residentWidth = groupedWidth
          + (groupedWidth > 0 && composeWidth > 0 ? 10 : 0)
          + composeWidth
        let declaredIndependentWidth = toolbarActions
          .filter { !groupedIDs.contains($0["id"] as? String ?? "") }
          .reduce(CGFloat.zero) { partial, desc in
            partial + (partial > 0 || residentWidth > 0 ? 10 : 0) + glassAction(desc).horizontalWidth
          }
        let maxTotalWidth = max(currentSize.width, residentWidth + declaredIndependentWidth)
        let safeBottom = view.window?.safeAreaInsets.bottom ?? view.safeAreaInsets.bottom
        let y = bounds.maxY - max(16, safeBottom + 8) - 44
        let x: CGFloat
        if !groupedActions.isEmpty {
          let centeredResidentX = round((bounds.width - residentWidth) / 2)
          x = max(14, min(centeredResidentX, bounds.width - 14 - maxTotalWidth))
        } else {
          x = max(14, bounds.width - 16 - maxTotalWidth)
        }
        let targetFrame = CGRect(x: x, y: y, width: maxTotalWidth, height: 44)
        if innerBottomBarHost.frame != targetFrame {
          UIView.performWithoutAnimation {
            innerBottomBarHost.transform = .identity
            innerBottomBarHost.alpha = 1
            innerBottomBarHost.frame = targetFrame
          }
        }
        innerBottomBarHost.isUserInteractionEnabled = railTransition == nil
        view.bringSubviewToFront(innerBottomBarHost)
      } else {
        setGlassHost(innerBottomBarHost, visible: false, state: innerBottomBarHost.model.state, animated: anim)
      }
    } else {
      setGlassHost(innerBottomBarHost, visible: false, state: innerBottomBarHost.model.state, animated: anim)
    }
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    updateFlutterSurface()

    updateBars()
  }

  private func updateFlutterSurface() {
    guard isViewLoaded else { return }
    let raised = hasVerticalBar && (canGoBack || railTransition != nil)
    flutterSurface.isHidden = !raised
    flutterSurface.isUserInteractionEnabled = raised
    guard let tabs = viewControllers.first as? NativeTabBarController else { return }
    // Raise only inside tab content. UIKit's navigation command container is
    // outside this controller and must remain above the actual page surface.
    if flutterSurface.superview !== tabs.view { tabs.view.addSubview(flutterSurface) }
    flutterSurface.frame = tabs.view.bounds
    tabs.setFlutterSurface(raised ? flutterSurface : nil)
    if raised {
      tabs.view.bringSubviewToFront(flutterSurface)
      view.bringSubviewToFront(navigationBar)
      view.bringSubviewToFront(toolbar)
      view.bringSubviewToFront(outerVideoButtons)
    }
  }

  private var freezesReturnCommands: Bool {
    railTransition?.returning == true && (railTransition?.interactive == true || railTransition?.committed == nil)
      && hasVerticalBar && barsVisible
      && !interactionBlocked && !playerFullScreen
  }

  private var returningToRoot: Bool {
    railTransition?.returning == true && railTransition?.interactive == false
      && railTransition?.committed == true && railTransition?.destinationSecondary == 0
  }

  private var enteringPage: Bool { railTransition.map { !$0.returning } ?? false }

  private var commandSecondary: CGFloat {
    if let state = railTransition, state.returning, !state.interactive,
      state.committed != nil, let destination = state.destinationSecondary { return destination }
    return railTransition?.secondary ?? (canGoBack ? 1 : 0)
  }

  private func updateBars() {
    guard navigationUpdateDepth == 0, !updatingBars, isViewLoaded, let content = topViewController else { return }
    updatingBars = true
    defer { updatingBars = false }
    updateFlutterSurface()
    let innerPortraitMode = isInnerPortrait
    if !innerPortraitMode {
      hideInnerPortraitChrome(animated: false)
      updateTopTabBar(animated: !interactionBlocked && view.window != nil && !playerFullScreen)
    }
    toolbar.isUserInteractionEnabled = railTransition == nil && !interactionBlocked
    if freezesReturnCommands {
      // Hold the complete rail while the finger controls the page, or while
      // the gesture recognizer has not decided whether to pop or cancel.
      glassCommands.isUserInteractionEnabled = false
      glassCommands.accessibilityElementsHidden = true
      updateSearchBar(animated: false)
      return
    }
    let fullScreen = playerFullScreen || (videoChrome?["fullScreen"] as? Bool ?? false)
    let managesVideo = !interactionBlocked && videoChrome != nil && !fullScreen && hasVerticalBar && canGoBack
    let isHomeTools = homeToolsRequested && !canGoBack
    // Root tools cannot masquerade as detail-page actions during a route change.
    let pageAllowed = canGoBack && !homeToolsRequested && !returningToRoot
    let visible = (hasVerticalBar || innerPortraitMode) && !interactionBlocked && !fullScreen
    let topIndependentActions = homeToolsRequested ? [] : pageActions.filter {
      ($0["placement"] as? String) == "topIndependent" && ($0["hidden"] as? Bool) != true
    }
    let toolbarActions = homeToolsRequested ? [] : pageActions.filter {
      !["home", "fullscreen"].contains($0["id"] as? String ?? "")
        && ($0["placement"] as? String) != "topIndependent"
    }
    let hasToolbarCommands = visible && pageAllowed && !toolbarActions.isEmpty
    let showsTopExtras = visible && pageAllowed && !topIndependentActions.isEmpty
    let showsToolbarActions = visible && pageAllowed && toolbarActions.contains { $0["hidden"] as? Bool != true }
    let showsActions = showsTopExtras || showsToolbarActions
    // On inner portrait, only pages with migrated native actions replace the
    // standard Flutter AppBar back button so standard pages keep title alignment.
    let showsBack = visible && canGoBack && (hasVerticalBar
      ? (!managesVideo || videoChrome?["frame"] != nil)
      : (showsActions && videoChrome == nil))
    let showsComment = visible && commentRequested && commentOwner != 0 && !returningToRoot
    let home = pageActions.first { ($0["id"] as? String) == "home" }
    let fullscreen = pageActions.first { ($0["id"] as? String) == "fullscreen" }
    let showsHome = visible && isHomeTools
    let showsToolbar = hasVerticalBar && (showsToolbarActions || showsComment)
    let animate = !interactionBlocked && view.window != nil && !UIAccessibility.isReduceMotionEnabled
      && (needsItemsUpdate || actionsOwner != renderedOwner || visible != barsVisible
        || showsHome != homeToolsVisible || showsActions != actionsVisible
        || showsBack != backButtonVisible)
    if hasVerticalBar {
      do { // Compare desired commands with UIKit on every layout; HDR can rebuild its bars.
        needsItemsUpdate = false
        content.navigationItem.hidesBackButton = true
        content.navigationItem.leftItemsSupplementBackButton = false
        let showsSharedGroup = visible && (showsHome || showsBack || railTransition != nil)
        let leadingItems: [[UIBarButtonItem]] = showsSharedGroup ? [[anchorItem]] : []
        updateSharedNavigationGroup(home: home, fullscreen: fullscreen)

        let signature = leadingItems.map { $0.map(ObjectIdentifier.init) }
        let realized = content.navigationItem.leadingItemGroups.map { $0.barButtonItems.map(ObjectIdentifier.init) }
        if signature != leadingSignature || realized != signature {
          leadingSignature = signature
          content.navigationItem.leadingItemGroups = leadingItems.map {
            .fixedGroup(representativeItem: nil, items: $0)
          }
        }
        var items = hasToolbarCommands ? makeToolbarItems(toolbarActions, owner: actionsOwner) : []
        if showsComment { items.append(makeCommentItem()) }
        let previous = (content.toolbarItems ?? []).filter { $0.identifier != "piliplus.toolbar.space" }
        if previous.map(ObjectIdentifier.init) != items.map(ObjectIdentifier.init) {
          let space = UIBarButtonItem(systemItem: .flexibleSpace)
          space.identifier = "piliplus.toolbar.space"
          content.setToolbarItems(items.isEmpty ? nil : [space] + items, animated: animate)
        }
        #if compiler(>=6.4)
          if #available(iOS 27.1, *) {
            content.navigationItem.verticalBarCompressionBehavior = .prefersBarItems
          }
        #endif
      }
    } else {
      needsItemsUpdate = false
      if !leadingSignature.isEmpty || !(content.navigationItem.leadingItemGroups.isEmpty) {
        leadingSignature = []
        content.navigationItem.leadingItemGroups = []
      }
      if content.toolbarItems != nil {
        content.setToolbarItems(nil, animated: false)
      }
    }
    let changed = visible != barsVisible || showsActions != actionsVisible
      || managesVideo != videoNavigationEnabled || showsHome != homeToolsVisible
      || showsBack != backButtonVisible
    renderedOwner = actionsOwner
    barsVisible = visible
    backButtonVisible = showsBack
    actionsVisible = showsActions
    videoNavigationEnabled = managesVideo
    homeToolsVisible = showsHome
    let navigationVisible = hasVerticalBar && visible
    if isNavigationBarHidden == navigationVisible {
      setNavigationBarHidden(!navigationVisible, animated: false)
    }
    if isToolbarHidden == showsToolbar {
      setToolbarHidden(!showsToolbar, animated: animate)
    }
    if hasVerticalBar {
      updateOuterVideoButtons(visible: visible && (showsHome || showsBack || railTransition != nil))
      if !showsHome || railTransition != nil { hidePublishDynamic() }
    } else {
      setOuterButtonsVisible(false)
      if innerPortraitMode {
        updateInnerPortraitChrome(
          visible: visible,
          showsBack: showsBack,
          showsHome: showsHome,
          showsComment: showsComment,
          topIndependentActions: topIndependentActions,
          toolbarActions: toolbarActions,
          animated: animate)
      } else {
        hidePublishDynamic()
      }
    }
    if showsComment != commentVisible || renderedCommentOwner != commentOwner {
      commentVisible = showsComment
      renderedCommentOwner = commentOwner
      onCommentVisibilityChange?(commentOwner, showsComment)
    }
    if changed { onVisibilityChange?(showsBack, showsActions, managesVideo, showsHome) }
    updateSearchBar(animated: animate)
  }

  private func requestBack() {
    guard barsVisible, canGoBack, railTransition == nil, !interactionBlocked, !backInFlight else { return }
    backInFlight = true
    onBack? { [weak self] in
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
        self?.backInFlight = false
      }
    }
  }

  private func trackSystemNavigation(_ enabled: Bool) {
    if !enabled {
      placementLink?.invalidate()
      placementLink = nil
      lastPresentedAnchor = nil
      stopPlacementAnimation()
      return
    }
    guard placementLink == nil else { return }
    let target = DuoRailDisplayLinkTarget()
    target.tick = { [weak self] in
      guard let self, self.navigationAnchor.window != nil else { return }
      let frame: CGRect
      if let source = self.navigationAnchor.layer.presentation(), let destination = self.view.layer.presentation() {
        frame = source.convert(self.navigationAnchor.bounds, to: destination)
      } else {
        frame = self.navigationAnchor.convert(self.navigationAnchor.bounds, to: self.view)
      }
      // Observe only UIKit's moving safe-area anchor. UIKit animates position;
      // there is no application-side spring integrator or per-frame layout.
      if self.lastPresentedAnchor != frame {
        self.lastPresentedAnchor = frame
        self.updateOuterVideoButtons(visible: true, presentedAnchor: frame)
      }
    }
    let link = CADisplayLink(target: target, selector: #selector(DuoRailDisplayLinkTarget.refresh))
    let maximum = Float(view.window?.windowScene?.screen.maximumFramesPerSecond ?? 60)
    link.preferredFrameRateRange = CAFrameRateRange(minimum: min(60, maximum), maximum: maximum, preferred: maximum)
    link.add(to: .main, forMode: .common)
    placementLink = link
  }

  private func stopPlacementAnimation() {
    guard let animator = placementAnimator else { return }
    let current = outerVideoButtons.layer.presentation()?.position ?? outerVideoButtons.layer.position
    animator.stopAnimation(true)
    placementAnimator = nil
    placementTarget = nil
    UIView.performWithoutAnimation { self.outerVideoButtons.layer.position = current }
  }

  private func placeCommandGroup(at center: CGPoint, immediately: Bool) {
    if immediately {
      stopPlacementAnimation()
      UIView.performWithoutAnimation { self.outerVideoButtons.layer.position = center }
      placementTarget = center
      return
    }
    guard placementTarget != center else { return }
    stopPlacementAnimation()
    placementTarget = center
    guard abs(outerVideoButtons.layer.position.y - center.y) > 0.25 || abs(outerVideoButtons.layer.position.x - center.x) > 0.25 else {
      outerVideoButtons.layer.position = center
      return
    }
    let animator = UIViewPropertyAnimator(duration: 0.22,
      timingParameters: UISpringTimingParameters())
    animator.addAnimations { self.outerVideoButtons.layer.position = center }
    animator.addCompletion { [weak self, weak animator] _ in
      guard let self, self.placementAnimator === animator else { return }
      self.placementAnimator = nil
    }
    placementAnimator = animator
    animator.startAnimation()
  }

  deinit {
    placementLink?.invalidate()
    keyboardObservers.forEach { NotificationCenter.default.removeObserver($0) }
  }

  private func setOuterButtonsVisible(_ visible: Bool) {
    guard outerButtonsVisible != visible else { return }
    outerButtonsVisible = visible
    trackSystemNavigation(visible)
    if visible && outerVideoButtons.isHidden { outerVideoButtons.isHidden = false }
    outerVideoButtons.isUserInteractionEnabled = visible
    var state = glassCommands.model.state
    state.visible = visible
    let anim = view.window != nil && !playerFullScreen
    glassCommands.model.update(state, animated: anim) { [weak self] in
      guard let self, !self.outerButtonsVisible else { return }
      self.outerVideoButtons.isHidden = true
    }
    if !visible && !anim { outerVideoButtons.isHidden = true }
  }

  private func updateOuterVideoButtons(visible: Bool, presentedAnchor: CGRect? = nil) {
    // The display-link anchor observer must obey the same return hold as the
    // page/toolbar updates; otherwise it can move the group during a swipe.
    if freezesReturnCommands { return }
    if enteringPage && videoNavigationEnabled && videoChrome?["frame"] == nil { return }
    guard visible, navigationAnchor.window == view.window, navigationAnchor.window != nil,
      !navigationAnchor.bounds.isEmpty else { setOuterButtonsVisible(false); return }
    let bounds = view.bounds
    let side = DuoRailSide.resolve(in: view) ?? .right
    let sideChanged = placedRailSide != nil && placedRailSide != side
    placedRailSide = side
    let hostInsets = topViewController?.view.safeAreaInsets ?? .zero
    let rail = max(72, side == .left ? max(view.safeAreaInsets.left, hostInsets.left)
      : max(view.safeAreaInsets.right, hostInsets.right))
    var anchorFrame = presentedAnchor ?? navigationAnchor.convert(navigationAnchor.bounds, to: view)
    if side == .right { trailingCommandTop = anchorFrame.minY }
    anchorFrame.origin.y = DuoRailPlacement.commandTop(side: side, anchorTop: anchorFrame.minY,
      trailingReference: trailingCommandTop)
    let secondary = commandSecondary
    let videoFrame = videoChrome?["frame"] as? [String: Double]
    var dockY = DuoRailPlacement.videoDockTop(bounds: bounds, side: side, railWidth: rail,
      anchorTop: anchorFrame.minY, frame: videoFrame, enabled: videoNavigationEnabled)
    let videoBottom = videoFrame?["bottom"]
    if let transition = railTransition {
      if transitionViewport != bounds.size {
        transitionViewport = bounds.size
        transitionDockY = dockY
      }
      if !transition.returning {
        transitionDockY = max(transitionDockY ?? dockY, dockY)
        dockY = max(anchorFrame.minY, transitionDockY ?? dockY)
      } else if transition.committed != true || transition.interactive {
        dockY = max(anchorFrame.minY, transitionDockY ?? dockY)
      }
    }
    // Keep below the system's actual moving anchor (including expanded island).
    let y = anchorFrame.minY + (dockY - anchorFrame.minY) * DuoRailMotion.dock(secondary)
    // Released returns use the confirmed destination, while held gestures
    // remain frozen above. Cancellation keeps the outgoing detail controls.
    // Entering commands belong to the destination from progress zero. The
    // existing committed/held/cancelled return policy remains unchanged.
    let detailCommands = enteringPage || secondary >= 0.7
    updateCommandRoles(detail: detailCommands, backOnly: detailCommands && pageBackOnly)
    let tabsTop = rootTabBarTop(in: bounds, side: side)
    let publishY = tabsTop - 52
    let publish = rootActions.first { $0["id"] as? String == "publishDynamic" }
    let standalonePublish = publish != nil && publishY >= anchorFrame.minY + 52
    let rootTools = rootActions.filter { !standalonePublish || $0["id"] as? String != "publishDynamic" }.map(glassAction)
    let commandBottom = standalonePublish ? publishY : tabsTop
    let slots = max(1, Int((commandBottom - anchorFrame.minY - 8) / 44))
    let overflow = rootTools.count > slots ? Array(rootTools.dropFirst(slots - 1)) : []
    let rootCommands = overflow.isEmpty ? rootTools : Array(rootTools.prefix(slots - 1)) + [
      DuoGlassAction(id: "railMore", symbol: "ellipsis", title: "更多")
    ]
    let rootHeight = CGFloat(rootCommands.count) * 44
    let height: CGFloat = detailCommands ? (displayedBackOnly ? 44 : 88) : rootHeight
    displayedGroupHeight = height
    let hasFullscreen = returningToRoot ? false : (railTransition == nil || railTransition?.returning == true
      ? pageActions.contains { $0["id"] as? String == "fullscreen" } : transitionHasFullscreen)
    fullscreenRequestedVisible = hasFullscreen && detailCommands
    let hasTopGlass = detailCommands || !rootCommands.isEmpty || fullscreenRequestedVisible
    glassCommands.isUserInteractionEnabled = railTransition == nil && hasTopGlass
    glassCommands.accessibilityElementsHidden = railTransition != nil || !hasTopGlass
    publishCommandGlass(detail: detailCommands, backOnly: displayedBackOnly,
      rootCommands: rootCommands, overflow: overflow)
    // Fixed host bounds leave room for outgoing glass to dematerialize and
    // prevent resizing SwiftUI's glass surface when switching to/from Mine.
    let totalHeight = max(Self.stableCommandHostHeight, rootHeight)
    let followsFinger = railTransition?.interactive ?? false
    // Only placement waits for the route to settle. Native glass, symbols and
    // independent controls retain their existing transition timing.
    let destinationY: CGFloat
    if railTransition != nil, let heldY = transitionPlacementY { destinationY = heldY }
    else if returningToRoot { destinationY = anchorFrame.minY }
    else if railTransition != nil, !followsFinger { destinationY = dockY }
    else { destinationY = y }
    let centerX = DuoRailPlacement.centerX(bounds: bounds, side: side, railWidth: rail, anchor: anchorFrame)
    if outerVideoButtons.bounds.size != CGSize(width: 44, height: totalHeight) {
      UIView.performWithoutAnimation {
        self.glassCommandHeight.constant = totalHeight
        self.outerVideoButtons.bounds.size = CGSize(width: 44, height: totalHeight)
        self.outerVideoButtons.layoutIfNeeded()
      }
    }
    let placementY = railTransition != nil ? destinationY : max(anchorFrame.minY, destinationY)
    placeCommandGroup(at: CGPoint(x: centerX, y: placementY),
      immediately: sideChanged || !outerButtonsVisible || railTransition != nil
        || (presentedAnchor != nil && placementAnimator == nil) || UIAccessibility.isReduceMotionEnabled)
    lastVideoBottom = videoBottom

    setOuterButtonsVisible(true)
    view.bringSubviewToFront(outerVideoButtons)
    if !detailCommands, railTransition == nil, standalonePublish, let publish {
      UIView.performWithoutAnimation {
        publishDynamicButton.center = CGPoint(x: centerX, y: publishY + 22)
      }
      setGlassHost(
        publishDynamicButton,
        visible: true,
        state: DuoGlassState(commands: [glassAction(publish)], visible: true, standalone: true),
        animated: true)
      view.bringSubviewToFront(publishDynamicButton)
    } else {
      hidePublishDynamic()
    }
  }

  private func rootTabBarTop(in bounds: CGRect, side: DuoRailSide) -> CGFloat {
    guard let tabs = viewControllers.first as? UITabBarController else { return bounds.maxY }
    let bar = tabs.tabBar.convert(tabs.tabBar.bounds, to: view)
    let atRail = side == .left ? bar.midX < bounds.minX + 84 : bar.midX > bounds.maxX - 84
    if atRail && bar.width > 0 && bar.width <= 84 && bar.minY > bounds.midY { return bar.minY }
    // UIKit can render the vertical tabs outside the UITabBar's own frame.
    let count = tabs.tabBar.items?.count ?? 0
    let bottom = view.window?.safeAreaInsets.bottom ?? view.safeAreaInsets.bottom
    return bounds.maxY - bottom - CGFloat(count) * 50 - 4
  }

  private func hidePublishDynamic() {
    setGlassHost(
      publishDynamicButton,
      visible: false,
      state: publishDynamicButton.model.state,
      animated: view.window != nil && !playerFullScreen)
  }

  func setRailTransition(_ state: DuoRailTransition) {
    guard state.id >= lastRailTransitionID else { return }
    if state.id != lastRailTransitionID || railTransition == nil {
      lastRailTransitionID = state.id
      transitionViewport = view.bounds.size
      // Capture the *displayed* detail location before Dart changes page owners.
      transitionDockY = state.returning ? (outerVideoButtons.layer.presentation()?.frame.minY ?? outerVideoButtons.frame.minY) : nil
      transitionHasFullscreen = pageActions.contains { $0["id"] as? String == "fullscreen" }
      stopPlacementAnimation()
      transitionPlacementY = outerButtonsVisible ? outerVideoButtons.layer.position.y : nil
      if state.active && state.returning {
        glassCommands.isUserInteractionEnabled = false
      }
    }
    railTransition = state.active ? state : nil
    if !state.active {
      transitionDockY = nil
      transitionPlacementY = nil
      // If a sliding-out search bar just completed its exit offscreen, clear
      // it immediately so it cannot snap back to tx=0 before Dart's follow-up
      // setSearchBar(visible: false) message arrives.
      if searchBarSlidingOut && state.returning && state.slideOffset > 0.5 {
        searchBarRequested = false
        searchBarOwner = 0
      }
    }
    updateBars()
  }

  private func prepareSharedNavigationGroup() {
    glassCommands.accessibilityIdentifier = "piliplus.navigation.group"
    glassCommands.widthAnchor.constraint(equalToConstant: 44).isActive = true
    glassCommandHeight.isActive = true
    outerVideoButtons.addArrangedSubview(glassCommands)
    glassCommands.install(inWindowRail: true)
    glassCommands.model.onAction = { [weak self] id in
      guard let self else { return }
      if id == "back" { self.requestBack() }
      else if self.canGoBack { self.requestNavigationCommand(id) }
      else { self.requestRootTool(id) }
    }
  }

  private func updateCommandRoles(detail: Bool, backOnly: Bool) {
    displayedDetailCommands = detail
    displayedBackOnly = backOnly
  }

  private func publishCommandGlass(detail: Bool, backOnly: Bool,
    rootCommands: [DuoGlassAction], overflow: [DuoGlassAction]) {
    let home = pageActions.first { $0["id"] as? String == "home" }
    let fullscreen = pageActions.first { $0["id"] as? String == "fullscreen" }
    var commands: [DuoGlassAction]
    let topExtras: [DuoGlassAction]
    if detail {
      commands = [DuoGlassAction(id: "back", symbol: "chevron.backward", title: "返回")]
      if !backOnly {
        commands.append(DuoGlassAction(id: "home", symbol: "house", title: "返回主页",
          enabled: home?["enabled"] as? Bool ?? true))
      }
      if !returningToRoot && !homeToolsRequested {
        topExtras = pageActions
          .filter { ($0["placement"] as? String) == "topIndependent" && ($0["hidden"] as? Bool) != true }
          .map(glassAction)
      } else {
        topExtras = []
      }
    } else {
      commands = rootCommands
      topExtras = []
    }
    let value = DuoGlassState(commands: commands,
      fullscreen: fullscreenRequestedVisible ? DuoGlassAction(id: "fullscreen", symbol: "arrow.up.left.and.arrow.down.right",
        title: "全屏", enabled: fullscreen?["enabled"] as? Bool ?? true) : nil,
      topExtras: topExtras,
      overflow: detail ? [] : overflow, visible: true, enabled: railTransition == nil)
    glassCommands.model.update(value, animated: outerButtonsVisible && view.window != nil)
  }

  private func updateSharedNavigationGroup(home: [String: Any]?, fullscreen: [String: Any]?) {
    if railTransition != nil && canGoBack && fullscreen != nil { transitionHasFullscreen = true }
  }

  private func requestRootTool(_ id: String) {
    guard barsVisible, homeToolsRequested, !canGoBack, railTransition == nil, !interactionBlocked,
      rootActions.contains(where: { $0["id"] as? String == id && $0["enabled"] as? Bool != false }) else { return }
    onPageAction?(rootActionsOwner, id, {})
  }

  private func pageActionsAllows(_ id: String) -> Bool {
    pageActions.contains { descriptor in
      guard descriptor["hidden"] as? Bool != true,
        descriptor["enabled"] as? Bool ?? true else { return false }
      if descriptor["id"] as? String == id { return true }
      if let menu = descriptor["menu"] as? [[String: Any]] {
        return menu.contains { $0["id"] as? String == id && ($0["enabled"] as? Bool ?? true) }
      }
      return false
    }
  }

  private func requestNavigationCommand(_ id: String) {
    guard barsVisible, canGoBack, railTransition == nil, !interactionBlocked else { return }
    if pageActionsAllows(id) {
      let key = "\(actionsOwner):\(id)"
      guard pendingActions.insert(key).inserted else { return }
      onPageAction?(actionsOwner, id) { [weak self] in self?.pendingActions.remove(key) }
    } else if id == "home", !backInFlight {
      backInFlight = true
      onHome? { [weak self] in self?.backInFlight = false }
    }
  }

  private func makeCommentItem() -> UIBarButtonItem {
    if let cached = cachedCommentItem, cached.0 == commentOwner, cached.1 == commentLabel { return cached.2 }
    let owner = commentOwner
    let descriptor: [String: Any] = ["id": "compose", "title": commentLabel]
    let handler: UIActionHandler = { [weak self] _ in
      guard let self, self.commentVisible, self.commentOwner == owner, !self.commentInFlight else { return }
      self.commentInFlight = true
      self.onCommentAction?(owner) { [weak self] in
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self?.commentInFlight = false }
      }
    }
    let image = UIImage(systemName: "square.and.pencil")
    let item: UIBarButtonItem
    if let cached = cachedCommentItem, cached.1 == commentLabel {
      item = cached.2
      rebind(item, action: UIAction(title: commentLabel, image: image, handler: handler), handler: handler)
      if enteringPage, let host = item.customView as? DuoGlassHost, host.window == nil {
        host.updateStandalone(host.model.state, animated: true, reattaching: true)
      }
    } else {
      item = makeHomeToolItem(descriptor, image: image, handler: handler, animateAppearance: enteringPage)
    }
    item.identifier = "piliplus.comment.compose"
    cachedCommentItem = (owner, commentLabel, item)
    if #available(iOS 27.0, *) { item.visibilityPriority = .high }
    if #available(iOS 27.1, *) { item.axisBehavior = .verticalPreferred }
    return item
  }

  private weak var avatarItem: UIBarButtonItem?
  /// Side of the avatar photo in points; Dart asks for a 120px image to match.
  private static let avatarSide: CGFloat = 38

  private var avatarURL: String?
  private var avatarTask: URLSessionDataTask?
  private func loadAvatar(_ url: String, into item: UIBarButtonItem, placeholder: String?) {
    avatarItem = item
    guard url != avatarURL else { return }
    cancelAvatar()
    avatarURL = url
    if item.image == nil, let placeholder { item.image = UIImage(systemName: placeholder) }
    guard let source = URL(string: url) else { return }
    avatarTask = URLSession.shared.dataTask(with: source) { [weak self, weak item] data, _, _ in
      guard let data, let image = UIImage(data: data) else { return }
      // Nearly fills the round glass button (about 48pt), leaving a thin ring,
      // so the photo reads as large as the search and notification icons.
      let size = CGSize(width: Self.avatarSide, height: Self.avatarSide)
      let circle = UIGraphicsImageRenderer(size: size).image { _ in
        UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).addClip()
        // Fill the circle, cropping the longer side.
        let scale = max(size.width / image.size.width, size.height / image.size.height)
        let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        image.draw(in: CGRect(
          x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2,
          width: drawn.width, height: drawn.height))
      }.withRenderingMode(.alwaysOriginal)
      DispatchQueue.main.async {
        guard let self, self.avatarURL == url else { return }
        item?.image = circle
      }
    }
    avatarTask?.resume()
  }

  private func cancelAvatar() {
    avatarTask?.cancel()
    avatarTask = nil
    avatarURL = nil
  }


  private func glassAction(_ descriptor: [String: Any]) -> DuoGlassAction {
    let id = descriptor["id"] as? String ?? ""
    let selected = descriptor["selected"] as? Bool ?? false
    let symbol: String
    switch id {
    case "search": symbol = "magnifyingglass"
    case "notifications": symbol = "envelope"
    case "home": symbol = "house"
    case "fullscreen": symbol = "arrow.up.left.and.arrow.down.right"
    case "mine": symbol = "person.crop.circle"
    case "like": symbol = selected ? "hand.thumbsup.fill" : "hand.thumbsup"
    case "favorite": symbol = selected ? "star.fill" : "star"
    case "comment": symbol = "bubble.right"
    case "repost": symbol = "arrowshape.turn.up.right"
    case "share": symbol = "square.and.arrow.up"
    case "reply": symbol = "arrowshape.turn.up.left.fill"
    case "compose": symbol = "square.and.pencil"
    case "scrollToTop": symbol = "arrow.up.to.line"
    case "splitRatio": symbol = "rectangle.split.2x1"
    case "openInBrowser": symbol = "safari"
    case "sort": symbol = "arrow.up.arrow.down"
    case "more": symbol = "ellipsis"
    default: symbol = "ellipsis"
    }
    let menuItems: [DuoGlassMenuItem] = (descriptor["menu"] as? [[String: Any]] ?? []).compactMap { entry in
      guard let itemId = entry["id"] as? String, let itemTitle = entry["title"] as? String else { return nil }
      return DuoGlassMenuItem(
        id: itemId,
        title: itemTitle,
        symbol: entry["symbol"] as? String,
        destructive: entry["destructive"] as? Bool ?? false,
        enabled: entry["enabled"] as? Bool ?? true)
    }
    let prominent = id == "compose" || id == "publishDynamic"
    let foreground: UIColor = prominent
      ? onAccentColor
      : (selected ? (descriptor["selectedColor"] as? Int).map(Self.color(argb:)) ?? accentColor : .label)
    return DuoGlassAction(id: id, symbol: descriptor["symbol"] as? String ?? symbol,
      title: descriptor["title"] as? String ?? "", count: descriptor["count"] as? String,
      enabled: descriptor["enabled"] as? Bool ?? true, selected: selected,
      color: foreground,
      tintColor: prominent ? accentColor : nil,
      badge: descriptor["badge"] as? String,
      menu: menuItems)
  }

  private func actionHandler(id: String, owner: Int) -> UIActionHandler {
    { [weak self] _ in
      guard let self, self.barsVisible, self.actionsOwner == owner,
        self.railTransition == nil, !self.interactionBlocked else { return }
      let key = "\(owner):\(id)"
      guard self.pendingActions.insert(key).inserted else { return }
      self.onPageAction?(owner, id) { [weak self] in self?.pendingActions.remove(key) }
    }
  }

  private func makeToolbarItems(_ descriptors: [[String: Any]], owner: Int) -> [UIBarButtonItem] {
    let grouped = descriptors.filter { $0["count"] != nil || ["like", "favorite", "comment", "repost", "share"].contains($0["id"] as? String ?? "") }
    let groupedIDs = Set(grouped.compactMap { $0["id"] as? String })
    var result = [UIBarButtonItem]()
    var inserted = false
    for descriptor in descriptors {
      let id = descriptor["id"] as? String ?? ""
      if groupedIDs.contains(id) {
        guard !inserted else { continue }
        inserted = true
        if statsHost == nil {
          let host = DuoGlassHost()
          host.install()
          host.widthAnchor.constraint(equalToConstant: 44).isActive = true
          statsHost = host
          let item = UIBarButtonItem(customView: host)
          item.identifier = "piliplus.actions.glassGroup"
          item.hidesSharedBackground = true
          item.sharesBackground = false
          if #available(iOS 27.0, *) { item.isPaddingRemoved = true }
          if #available(iOS 27.1, *) { item.axisBehavior = .verticalPreferred }
          statsItem = item
        }
        guard let host = statsHost, let item = statsItem else { continue }
        let actions = grouped.filter { $0["hidden"] as? Bool != true }.map(glassAction)
        let height = actions.reduce(CGFloat.zero) { $0 + $1.height }
        if host.frame.size != CGSize(width: 44, height: height) {
          host.frame.size = CGSize(width: 44, height: height)
          host.invalidateIntrinsicContentSize()
        }
        let changed = host.model.state.commands != actions || statsOwner != owner
        if changed {
          host.model.onAction = { [weak self] id in self?.actionHandler(id: id, owner: owner)(UIAction { _ in }) }
          let state = DuoGlassState(commands: actions, visible: true)
          if enteringPage && host.window == nil {
            host.updateStandalone(state, animated: true, reattaching: true)
          } else {
            host.model.update(state, animated: host.window != nil)
          }
          host.invalidateIntrinsicContentSize()
          item.menuRepresentation = UIMenu(title: "页面操作", children: grouped.map { descriptor in
            let action = glassAction(descriptor)
            return UIAction(title: action.title, image: UIImage(systemName: action.symbol),
              attributes: action.enabled ? [] : [.disabled], handler: actionHandler(id: action.id, owner: owner))
          })
          statsOwner = owner
        }
        result.append(item)
      } else { result.append(makeActionItem(descriptor, owner: owner)) }
    }
    return result
  }

  private func makeActionItem(_ descriptor: [String: Any], owner: Int) -> UIBarButtonItem {
    let id = descriptor["id"] as? String ?? ""
    let signature = NSDictionary(dictionary: descriptor)
    let action = glassAction(descriptor)
    let handler = actionHandler(id: id, owner: owner)
    let image = UIImage(systemName: action.symbol)
    let menu = UIAction(title: action.title, image: image, handler: handler)
    if let cached = itemCache[id], cached.0 == signature {
      if cached.1 != owner { rebind(cached.2, action: menu, handler: handler) }
      if enteringPage, let host = cached.2.customView as? DuoGlassHost,
        host.window == nil, !host.hasPendingAppearance {
        host.updateStandalone(host.model.state, animated: true, reattaching: true)
      }
      itemCache[id] = (signature, owner, cached.2)
      return cached.2
    }
    if let cached = itemCache[id] {
      let item = cached.2
      rebind(item, action: menu, handler: handler)
      if let host = item.customView as? DuoGlassHost {
        var state = host.model.state
        state.commands = [action]
        state.visible = descriptor["hidden"] as? Bool != true
        // Keep the item slot until the renderer finishes dematerializing. This
        // uses the system animation completion, never an assumed time delay.
        item.isHidden = false
        host.updateStandalone(state, animated: view.window != nil, reattaching: enteringPage) { [weak item, weak host] in
          guard let host, !host.model.state.visible else { return }
          item?.isHidden = true
        }
        host.invalidateIntrinsicContentSize()
      }
      item.isEnabled = action.enabled
      itemCache[id] = (signature, owner, item)
      return item
    }
    // Independent controls use the same native interactive glass renderer,
    // with the system materialize transition and stable toolbar item identity.
    let item = makeHomeToolItem(descriptor, image: image, handler: handler,
      animateAppearance: id == "scrollToTop" || enteringPage)
    item.identifier = "piliplus.action.\(id)"
    item.isHidden = descriptor["hidden"] as? Bool ?? false
    item.isEnabled = action.enabled
    item.sharesBackground = false
    if #available(iOS 27.0, *) { item.visibilityPriority = .high }
    if #available(iOS 27.1, *) { item.axisBehavior = .verticalPreferred }
    itemCache[id] = (signature, owner, item)
    return item
  }

  private static func color(argb: Int) -> UIColor {
    UIColor(
      red: CGFloat((argb >> 16) & 0xff) / 255, green: CGFloat((argb >> 8) & 0xff) / 255,
      blue: CGFloat(argb & 0xff) / 255, alpha: CGFloat((argb >> 24) & 0xff) / 255)
  }

  private func rebind(_ item: UIBarButtonItem, action: UIAction, handler: @escaping UIActionHandler) {
    if let host = item.customView as? DuoGlassHost {
      host.model.onAction = { _ in handler(action) }
      item.menuRepresentation = action
    } else { item.primaryAction = action }
  }

  private func makeHomeToolItem(_ descriptor: [String: Any], image: UIImage?,
    handler: @escaping UIActionHandler, animateAppearance: Bool = false) -> UIBarButtonItem {
    let action = glassAction(descriptor)
    let host = DuoGlassHost(frame: CGRect(x: 0, y: 0, width: 44, height: 44))
    host.install()
    host.widthAnchor.constraint(equalToConstant: 44).isActive = true
    host.heightAnchor.constraint(equalToConstant: 44).isActive = true
    host.model.onAction = { _ in handler(UIAction { _ in }) }
    let state = DuoGlassState(commands: [action], visible: descriptor["hidden"] as? Bool != true,
      standalone: true)
    if animateAppearance { host.updateStandalone(state, animated: true) }
    else { host.model.update(state, animated: false) }
    let item = UIBarButtonItem(customView: host)
    item.hidesSharedBackground = true
    item.sharesBackground = false
    if #available(iOS 27.0, *) { item.isPaddingRemoved = true }
    item.title = action.title
    item.accessibilityLabel = action.title
    item.menuRepresentation = UIAction(title: action.title, image: image, handler: handler)
    return item
  }

  override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
    topViewController?.supportedInterfaceOrientations ?? super.supportedInterfaceOrientations
  }
  override var childForStatusBarStyle: UIViewController? { topViewController }
  override var childForStatusBarHidden: UIViewController? { topViewController }
  override var childForHomeIndicatorAutoHidden: UIViewController? { topViewController }
}
