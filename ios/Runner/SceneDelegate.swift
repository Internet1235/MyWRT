import Flutter
import UIKit

/// The order matches the four Prism destinations. Only stable IDs cross the channel.
enum RouterTab: String, CaseIterable {
  case home, devices, apps, config

  var shortcutType: String { "mywrt.tab." + rawValue }

  var symbol: String {
    switch self {
    case .home: return "house"
    case .devices: return "desktopcomputer"
    case .apps: return "square.grid.2x2"
    case .config: return "slider.horizontal.3"
    }
  }

  static func shortcut(_ type: String) -> RouterTab? {
    allCases.first { $0.shortcutType == type }
  }
}

final class RouterViewController: FlutterViewController {
  var tabCommands: [UIKeyCommand] = []
  var selectTab: ((RouterTab) -> Void)?

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    configureStatusBarScrolling()
  }

  func configureStatusBarScrolling() {
    // iPhone ignores the status bar when multiple scroll views opt in.
    // Keep Flutter's event relay and opt its sibling accessibility views out.
    let scrolls = view.subviews.compactMap { $0 as? UIScrollView }
    guard scrolls.contains(where: { $0.delegate === self }) else { return }
    for scroll in scrolls where scroll.delegate !== self && scroll.scrollsToTop {
      scroll.scrollsToTop = false
    }
  }

  func configureTabs(_ labels: [String]) {
    tabCommands.forEach { removeKeyCommand($0) }
    tabCommands = zip(RouterTab.allCases, labels).enumerated().map { index, item in
      let command = UIKeyCommand(input: String(index + 1), modifierFlags: .command,
                                 action: #selector(handleTabKey(_:)))
      command.discoverabilityTitle = item.1
      return command
    }
    tabCommands.forEach { addKeyCommand($0) }
  }

  @objc private func handleTabKey(_ command: UIKeyCommand) {
    guard let index = tabCommands.firstIndex(where: { $0.input == command.input }) else { return }
    selectTab?(RouterTab.allCases[index])
  }
}

/// The Flutter engine's drawable stays at the source window size for the
/// entire presentation. UIKit clips that canvas and owns the sheet motion;
/// only the Flutter content viewport changes with the actual detent. This
/// avoids reallocating/stretching the Metal drawable on every finger frame.
private final class RouterSheetContent: UIViewController, UIGestureRecognizerDelegate {
  private let flutter: RouterViewController
  private let canvasSize: CGSize
  private let viewport: FlutterMethodChannel
  private static let probe = ProcessInfo.processInfo.arguments.contains("-mywrt.sheetProbe")
  private var lastSize: CGSize = .zero
  private var lastInsets: UIEdgeInsets = .zero

  init(flutter: RouterViewController, canvasSize: CGSize) {
    self.flutter = flutter
    self.canvasSize = canvasSize
    viewport = FlutterMethodChannel(name: "mywrt/native-sheet-viewport",
                                    binaryMessenger: flutter.binaryMessenger)
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.clipsToBounds = true
    addChild(flutter)
    flutter.view.autoresizingMask = []
    flutter.view.frame = CGRect(origin: .zero, size: canvasSize)
    view.addSubview(flutter.view)
    flutter.didMove(toParent: self)

    // Flutter scrollables aren't UIScrollViews. Reserve body pans for the
    // engine without cancelling its raw touches or consuming button taps.
    let bodyPan = UIPanGestureRecognizer()
    bodyPan.cancelsTouchesInView = false
    bodyPan.delaysTouchesEnded = false
    bodyPan.delegate = self
    view.addGestureRecognizer(bodyPan)
  }

  func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
    guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
    // Let horizontal controls (especially UISwitch) track their own drags.
    let velocity = pan.velocity(in: view)
    return abs(velocity.y) > abs(velocity.x)
  }

  func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                         shouldReceive touch: UITouch) -> Bool {
    // Match Prism's sheetAppBarHeight. Latch ownership at touch-down so a
    // drag crossing the header never changes owner midway through a scroll.
    touch.location(in: view).y >= 68
  }

  func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                         shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
    guard other is UIPanGestureRecognizer, !(other is UIScreenEdgePanGestureRecognizer),
          let ancestor = other.view, let container = presentationController?.containerView else {
      return false
    }
    return view.isDescendant(of: ancestor) && ancestor.isDescendant(of: container)
  }

  override func viewDidLayoutSubviews() {
    super.viewDidLayoutSubviews()
    publishViewport()
  }

  override func viewSafeAreaInsetsDidChange() {
    super.viewSafeAreaInsetsDidChange()
    publishViewport()
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    publishViewport()
  }

  private func publishViewport() {
    let size = view.bounds.size
    let safe = view.safeAreaInsets
    guard size.width > 0, size.height > 0,
          size != lastSize || safe != lastInsets else { return }
    lastSize = size
    lastInsets = safe
    if Self.probe {
      NSLog("MYWRT_FIXED_VIEWPORT visible=%.1fx%.1f canvas=%.1fx%.1f",
            size.width, size.height, flutter.view.bounds.width, flutter.view.bounds.height)
    }
    viewport.invokeMethod("viewport", arguments: [
      "width": Double(size.width), "height": Double(size.height),
      "left": Double(safe.left), "right": Double(safe.right),
      "bottom": Double(safe.bottom)
    ])
  }

  override var childForStatusBarStyle: UIViewController? { flutter }
  override var childForStatusBarHidden: UIViewController? { flutter }
}

/// Preserve one live Flutter engine and controller. UIKit owns the native
/// presentation; the covered page uses its pre-presentation visual snapshot.
final class RouterSheetRoot: UIViewController, UISheetPresentationControllerDelegate {
  private let flutter: RouterViewController
  private var sheetContent: RouterSheetContent?
  private var backdrop: UIView?
  private var onDismiss: FlutterResult?
  private var dismissWhenPresented = false

  init(flutter: RouterViewController) {
    self.flutter = flutter
    super.init(nibName: nil, bundle: nil)
  }

  required init?(coder: NSCoder) { fatalError() }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    flutter.view.backgroundColor = .systemBackground
    embedFlutter()
  }

  @available(iOS 26.0, *)
  override var prefersInterfaceOrientationLocked: Bool { true }

  override var childForStatusBarStyle: UIViewController? { flutter.parent === self ? flutter : nil }
  override var childForStatusBarHidden: UIViewController? { flutter.parent === self ? flutter : nil }
  override var childForHomeIndicatorAutoHidden: UIViewController? { flutter.parent === self ? flutter : nil }

  func prepareSheet() -> Bool {
    guard backdrop == nil, presentedViewController == nil,
          flutter.parent === self, viewIfLoaded?.window != nil,
          let snapshot = flutter.view.snapshotView(afterScreenUpdates: false) else { return false }
    snapshot.frame = view.bounds
    snapshot.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    snapshot.accessibilityElementsHidden = true
    view.addSubview(snapshot)
    backdrop = snapshot
    return true
  }

  func presentSheet(fractions: [Double], dark: Bool, result: @escaping FlutterResult) {
    guard backdrop != nil, onDismiss == nil, presentedViewController == nil,
          flutter.parent === self else { return result(false) }
    flutter.willMove(toParent: nil)
    flutter.view.removeFromSuperview()
    flutter.removeFromParent()
    let content = RouterSheetContent(flutter: flutter, canvasSize: view.bounds.size)
    content.modalPresentationStyle = .pageSheet
    content.overrideUserInterfaceStyle = dark ? .dark : .light
    sheetContent = content
    if let presentation = content.sheetPresentationController {
      // Pair the default half/full stops with UIKit's interactive detents.
      if fractions == [9.0 / 16.0, 0.9] {
        presentation.detents = [.medium(), .large()]
      } else if #available(iOS 16, *) {
        presentation.detents = fractions.enumerated().map { index, fraction in
          .custom(identifier: .init("mywrt.\(index)")) { context in
            context.maximumDetentValue * fraction
          }
        }
      } else {
        presentation.detents = fractions.count > 1 ? [.medium(), .large()] : [.medium()]
      }
      // Flutter owns content scrolling. Avoid having UIKit drive a detent
      // resize from the same gesture through Flutter's scroll-to-top relay.
      presentation.prefersScrollingExpandsWhenScrolledToEdge = false
      presentation.prefersGrabberVisible = true
      presentation.delegate = self
    }
    onDismiss = result
    present(content, animated: true) { [weak self] in
      guard let self else { return }
      if self.dismissWhenPresented { self.dismissSheet() }
    }
  }

  func dismissSheet() {
    guard onDismiss != nil, let content = sheetContent, !content.isBeingDismissed else { return }
    if content.isBeingPresented {
      dismissWhenPresented = true
      return
    }
    dismissWhenPresented = false
    content.dismiss(animated: true) { [weak self] in self?.returnFromSheet() }
  }

  func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
    returnFromSheet()
  }

  func revealPage() {
    guard onDismiss == nil else { return }
    backdrop?.removeFromSuperview()
    backdrop = nil
  }

  private func returnFromSheet() {
    guard let reply = onDismiss else { return }
    onDismiss = nil
    dismissWhenPresented = false
    flutter.willMove(toParent: nil)
    flutter.view.removeFromSuperview()
    flutter.removeFromParent()
    sheetContent = nil
    flutter.beginAppearanceTransition(true, animated: false)
    embedFlutter()
    flutter.endAppearanceTransition()
    if let backdrop { view.bringSubviewToFront(backdrop) }
    reply(true)
  }

  private func embedFlutter() {
    addChild(flutter)
    flutter.view.frame = view.bounds
    flutter.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    view.addSubview(flutter.view)
    flutter.didMove(toParent: self)
  }
}

/// Obscure the entire window, including any presented router sheet, only
/// while backgrounded. UIKit handles appearance and Reduce Transparency.
@MainActor final class RouterSnapshotCover {
  private var cover: UIVisualEffectView?

  func show(in window: UIWindow) {
    guard cover == nil else { return }
    let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
    blur.frame = window.bounds
    blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    blur.accessibilityElementsHidden = true
    UIView.performWithoutAnimation {
      window.addSubview(blur)
      blur.layoutIfNeeded()
    }
    cover = blur
  }

  func hide() {
    cover?.removeFromSuperview()
    cover = nil
  }
}

class SceneDelegate: FlutterSceneDelegate {
  private let cover = RouterSnapshotCover()

  override func sceneDidEnterBackground(_ scene: UIScene) {
    if let window { cover.show(in: window) }
    super.sceneDidEnterBackground(scene)
  }

  override func sceneWillEnterForeground(_ scene: UIScene) {
    cover.hide()
    super.sceneWillEnterForeground(scene)
  }

  private var channel: FlutterMethodChannel?
  private var pending: RouterTab?
  private var ready = false
  private let feedback = UISelectionFeedbackGenerator()

  override func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
                      options connectionOptions: UIScene.ConnectionOptions) {
    super.scene(scene, willConnectTo: session, options: connectionOptions)
    guard let controller = window?.rootViewController as? RouterViewController else { return }
    window?.rootViewController = RouterSheetRoot(flutter: controller)
    pending = connectionOptions.shortcutItem.flatMap { RouterTab.shortcut($0.type) }
    controller.selectTab = { [weak self] tab in self?.route(tab) }
    let bridge = FlutterMethodChannel(name: "mywrt/navigation", binaryMessenger: controller.binaryMessenger)
    channel = bridge
    bridge.setMethodCallHandler { [weak self, weak controller] call, reply in
      guard let self, let controller else { return reply(FlutterMethodNotImplemented) }
      switch call.method {
      case "attach":
        guard let labels = call.arguments as? [String], labels.count == RouterTab.allCases.count else {
          return reply(FlutterError(code: "ARG", message: "Expected four tab labels", details: nil))
        }
        controller.configureTabs(labels)
        UIApplication.shared.shortcutItems = zip(RouterTab.allCases, labels).map { tab, title in
          UIApplicationShortcutItem(type: tab.shortcutType, localizedTitle: title,
            localizedSubtitle: nil, icon: UIApplicationShortcutIcon(systemImageName: tab.symbol), userInfo: nil)
        }
        self.ready = true
        let initial = self.pending
        self.pending = nil
        reply(initial?.rawValue)
      case "detach":
        self.ready = false
        controller.configureTabs([])
        reply(nil)
      case "pageChanged":
        if self.ready { self.feedback.selectionChanged() }
        reply(nil)
      default:
        reply(FlutterMethodNotImplemented)
      }
    }
  }

  private func route(_ tab: RouterTab) {
    guard window?.rootViewController?.presentedViewController == nil else { return }
    if ready { channel?.invokeMethod("select", arguments: tab.rawValue) }
    else { pending = tab }
  }

  override func windowScene(_ windowScene: UIWindowScene,
                            performActionFor shortcutItem: UIApplicationShortcutItem,
                            completionHandler: @escaping (Bool) -> Void) {
    guard let tab = RouterTab.shortcut(shortcutItem.type) else {
      return super.windowScene(windowScene, performActionFor: shortcutItem, completionHandler: completionHandler)
    }
    route(tab)
    completionHandler(true)
  }
}
