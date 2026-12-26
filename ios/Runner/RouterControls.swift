import Flutter
import UIKit

typealias ControlProps = [String: Any]

extension Dictionary where Key == String, Value == Any {
  func number(_ key: String, _ fallback: CGFloat = 0) -> CGFloat {
    guard let n = self[key] as? NSNumber else { return fallback }
    return CGFloat(n.doubleValue)
  }

  func flag(_ key: String, _ fallback: Bool = false) -> Bool {
    self[key] as? Bool ?? fallback
  }

  func color(_ key: String) -> UIColor {
    let argb = (self[key] as? NSNumber)?.uint32Value ?? 0
    func component(_ shift: Int) -> CGFloat { CGFloat((argb >> shift) & 255) / 255 }
    return UIColor(red: component(16), green: component(8), blue: component(0), alpha: component(24))
  }
}

private func glyph(_ value: Any?, size: CGFloat) -> UIImage? {
  guard let bytes = value as? FlutterStandardTypedData, size > 0,
        let image = UIImage(data: bytes.data, scale: 96 / size) else { return nil }
  return image.withRenderingMode(.alwaysTemplate)
}

final class RouterControlFactory: NSObject, FlutterPlatformViewFactory {
  let messenger: FlutterBinaryMessenger
  init(_ messenger: FlutterBinaryMessenger) { self.messenger = messenger }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withFrame frame: CGRect, viewIdentifier id: Int64, arguments args: Any?) -> FlutterPlatformView {
    let channel = FlutterMethodChannel(name: "mywrt/control/\(id)", binaryMessenger: messenger)
    return RouterControl(frame: frame, props: args as? ControlProps ?? [:], channel: channel)
  }
}

final class RouterControl: NSObject, FlutterPlatformView {
  private let channel: FlutterMethodChannel
  let host: RouterControlView

  init(frame: CGRect, props: ControlProps, channel: FlutterMethodChannel) {
    self.channel = channel
    // Only enable optional captures after Flutter's onPlatformViewCreated has
    // registered its method handler and explicitly sends the first update.
    var initial = props
    initial.removeValue(forKey: "captureRest")
    host = RouterControlView(frame: frame, props: initial)
    super.init()
    host.send = { [weak self] event, value in self?.channel.invokeMethod(event, arguments: value) }
    if let toolbar = host.control as? RouterToolbar {
      toolbar.send = { [weak self] event, value in self?.channel.invokeMethod(event, arguments: value) }
    }
    if let source = host.control as? RouterMenuSource {
      source.loadMenu = { [weak self] completion in
        guard let self else { return completion([]) }
        self.channel.invokeMethod("loadMenu", arguments: nil) { response in
          completion(response as? [ControlProps] ?? [])
        }
      }
    }
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "retiring", let retiring = call.arguments as? Bool {
        self?.host.accessibilityElementsHidden = retiring
        self?.host.isUserInteractionEnabled = !retiring
        return result(nil)
      }
      if call.method == "chromeFrame" {
        guard let image = self?.host.chromeFrame() else { return result(nil) }
        // Encoding a tab bar must not block touches or the next scene commit.
        DispatchQueue.global(qos: .utility).async {
          let bytes = image.pngData()
          DispatchQueue.main.async { result(bytes.map { FlutterStandardTypedData(bytes: $0) }) }
        }
        return
      }
      guard call.method == "update", let props = call.arguments as? ControlProps else {
        return result(FlutterMethodNotImplemented)
      }
      self?.host.update(props)
      result(nil)
    }
  }

  func view() -> UIView { host }
  deinit { channel.setMethodCallHandler(nil) }
}

final class RouterControlView: UIView, UITabBarDelegate, UITextFieldDelegate {
  let control: UIView
  var send: ((String, Any?) -> Void)?
  private var captureSwitchRest = false
  private var switchTintARGB: UInt32?
  private var lastRestKey: String?
  private var scheduledRestKey: String?
  private var restWork: DispatchWorkItem?
  private var restEarliest: CFTimeInterval = 0

  init(frame: CGRect, props: ControlProps) {
    switch props["kind"] as? String {
    case "dock": control = UITabBar()
    case "switch": control = UISwitch()
    case "segmented": control = RouterSegmentedControl()
    case "searchField": control = RouterSearchField()
    case "toolbar": control = RouterToolbar()
    case "rowButton": control = RouterButton()
    case "pathField":
      let field = RouterPathField()
      field.text = props["initial"] as? String
      field.inset = props.number("inset")
      field.autocapitalizationType = .none
      field.autocorrectionType = .no
      field.spellCheckingType = .no
      field.returnKeyType = .done
      field.accessibilityIdentifier = "mywrt.filePath"
      control = field
    default: control = UIView()
    }
    super.init(frame: frame)
    backgroundColor = .clear
    addSubview(control)
    (control as? UITabBar)?.delegate = self
    if let button = control as? RouterButton {
      button.action = { [weak self] id in self?.send?("menu", id) }
      button.addAction(UIAction { [weak self, weak button] _ in
        if button?.showsMenuAsPrimaryAction == false { self?.send?("press", nil) }
      }, for: .primaryActionTriggered)
    }
    if let toggle = control as? UISwitch {
      toggle.translatesAutoresizingMaskIntoConstraints = false
      NSLayoutConstraint.activate([
        toggle.centerXAnchor.constraint(equalTo: centerXAnchor),
        toggle.centerYAnchor.constraint(equalTo: centerYAnchor)
      ])
      toggle.accessibilityIdentifier = "mywrt.switch"
      toggle.addTarget(self, action: #selector(switchChanged(_:)), for: .valueChanged)
    }
    if let segments = control as? UISegmentedControl {
      segments.addTarget(self, action: #selector(segmentChanged(_:)), for: .valueChanged)
    }
    if let field = control as? RouterPathField {
      field.delegate = self
      field.addTarget(self, action: #selector(pathChanged(_:)), for: .editingChanged)
    }
    if let field = control as? RouterSearchField {
      field.delegate = self
      field.addTarget(self, action: #selector(searchChanged(_:)), for: .editingChanged)
    }
    update(props)
  }

  required init?(coder: NSCoder) { fatalError() }

  // Freeze only this control's composited pixels. Rendering its CALayer
  // directly loses the system glass, selected tab and dynamic icon colors.
  func chromeFrame() -> UIImage? {
    guard window != nil, !bounds.isEmpty,
          control is RouterToolbar || control is UITabBar || control is UISegmentedControl,
          (control as? UIControl)?.isTracking != true else { return nil }
    var node: UIView? = self
    while let view = node {
      guard !view.isHidden, view.alpha >= 0.99 else { return nil }
      node = view.superview
    }
    if let toolbar = control as? RouterToolbar, !toolbar.isAtRest { return nil }
    let format = UIGraphicsImageRendererFormat.default()
    format.opaque = false
    var complete = false
    let image = UIGraphicsImageRenderer(size: bounds.size, format: format).image { _ in
      complete = drawHierarchy(in: bounds, afterScreenUpdates: false)
    }
    return complete ? image : nil
  }

  func update(_ p: ControlProps) {
    let style: UIUserInterfaceStyle = p.flag("dark") ? .dark : .light
    let direction: UISemanticContentAttribute = p.flag("rtl") ? .forceRightToLeft : .forceLeftToRight
    if overrideUserInterfaceStyle != style { overrideUserInterfaceStyle = style }
    if semanticContentAttribute != direction { semanticContentAttribute = direction }
    let label = p["label"] as? String
    if control.accessibilityLabel != label { control.accessibilityLabel = label }
    if !(control is UISwitch) {
      let tint = p.color("tint")
      if control.tintColor != tint { control.tintColor = tint }
    }
    if let ui = control as? UIControl {
      let enabled = p.flag("enabled", true)
      if ui.isEnabled != enabled { ui.isEnabled = enabled }
    }
    switch control {
    case let field as RouterSearchField:
      field.configure(p)
    case let field as RouterPathField:
      // UIKit owns the live text, selection and marked range across Flutter rebuilds.
      let size = p.number("font", 17)
      field.font = .systemFont(ofSize: size)
      field.textColor = p.color("ink")
      field.keyboardAppearance = p.flag("dark") ? .dark : .light
      field.textAlignment = p.flag("rtl") ? .right : .left
      // Match the spacing of Prism's CupertinoSystemText body next to its hint.
      field.defaultTextAttributes[.kern] = size * 0.025
    case let toggle as UISwitch:
      captureSwitchRest = p.flag("captureRest")
      // Only customize the system's on-state color. UIKit owns the off color,
      // thumb, intrinsic size, touch feedback and animations.
      let accent = (p["tint"] as? NSNumber)?.uint32Value
      if switchTintARGB != accent {
        switchTintARGB = accent
        toggle.onTintColor = accent == nil ? nil : p.color("tint")
      }
      let value = p.flag("value")
      let animated = toggle.window != nil && !p.flag("reduce")
      let changed = toggle.isOn != value
      if changed {
        if animated { restEarliest = CACurrentMediaTime() + 0.3 }
        toggle.setOn(value, animated: animated)
      }
      scheduleSwitchRest(delay: 0.03)
    case let segments as RouterSegmentedControl:
      segments.configure(p)
    case let toolbar as RouterToolbar: toolbar.configure(p)
    case let button as RouterButton:
      button.configure(p, reduceMotion: p.flag("reduce"))
      button.accessibilityIdentifier = p.flag("menu") ? "mywrt.row.menu" : "mywrt.row.action"
    case let bar as UITabBar:
      configureTabs(bar, p)
      let index = p["index"] as? Int ?? -1
      if let items = bar.items, items.indices.contains(index), bar.selectedItem !== items[index] {
        bar.selectedItem = items[index]
      }
    default: break
    }
    setNeedsLayout()
  }

  // Preserve the item identities across page swipes so that UIKit can
  // animate the selection. Leave both appearances at their system defaults.
  private var tabIcons: [Data?] = []

  private func configureTabs(_ bar: UITabBar, _ p: ControlProps) {
    let ink = p.color("ink")
    if bar.unselectedItemTintColor != ink { bar.unselectedItemTintColor = ink }
    let titles = p["labels"] as? [String] ?? []
    let icons = p["icons"] as? [Any] ?? []
    if bar.items?.count != titles.count {
      bar.items = titles.enumerated().map { UITabBarItem(title: $0.element, image: nil, tag: $0.offset) }
      tabIcons = Array(repeating: nil, count: titles.count)
    }
    for (index, item) in (bar.items ?? []).enumerated() {
      if item.title != titles[index] { item.title = titles[index] }
      let icon = index < icons.count ? icons[index] as? FlutterStandardTypedData : nil
      if tabIcons[index] != icon?.data {
        tabIcons[index] = icon?.data
        item.image = glyph(icon, size: 26)
      }
    }
  }

  func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
    send?("change", item.tag)
  }

  @objc private func switchChanged(_ toggle: UISwitch) {
    guard toggle.isEnabled else { return }
    restEarliest = CACurrentMediaTime() + 0.3
    send?("change", toggle.isOn)
    scheduleSwitchRest(delay: 0.03)
  }

  // The source tile moves between Flutter's route and the list by GlobalKey.
  // A native platform view cannot be transformed with that Flutter raster.
  // Capture real, unstyled UISwitch pixels only on rest state changes, so the
  // non-interactive zoom tile has the identical system appearance.
  private func switchRestKey() -> String? {
    guard captureSwitchRest, let toggle = control as? UISwitch,
          bounds.width > 0, bounds.height > 0 else { return nil }
    return "\(toggle.isOn)-\(toggle.isEnabled)-\(switchTintARGB ?? 0)-\(overrideUserInterfaceStyle.rawValue)-\(semanticContentAttribute.rawValue)-\(bounds.width)-\(bounds.height)"
  }

  private func scheduleSwitchRest(delay: Double) {
    guard let key = switchRestKey(), key != lastRestKey, key != scheduledRestKey else { return }
    restWork?.cancel()
    scheduledRestKey = key
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.scheduledRestKey = nil
      guard self.switchRestKey() == key, self.window != nil, self.send != nil else { return }
      var visible: UIView? = self
      while let view = visible {
        guard !view.isHidden, view.alpha > 0.1 else { return }
        visible = view.superview
      }
      let format = UIGraphicsImageRendererFormat.default()
      format.opaque = false
      let image = UIGraphicsImageRenderer(size: self.bounds.size, format: format).image { context in
        self.layer.render(in: context.cgContext)
      }
      guard let bytes = image.pngData() else { return }
      self.lastRestKey = key
      self.send?("restImage", FlutterStandardTypedData(bytes: bytes))
    }
    restWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + max(delay, restEarliest - CACurrentMediaTime()), execute: work)
  }

  @objc private func segmentChanged(_ segments: UISegmentedControl) {
    guard segments.isEnabled, segments.selectedSegmentIndex != UISegmentedControl.noSegment else { return }
    send?("change", segments.selectedSegmentIndex)
  }

  @objc private func pathChanged(_ field: UITextField) {
    send?("edit", field.text ?? "")
  }

  @objc private func searchChanged(_ field: RouterSearchField) {
    guard !field.isSynchronizing else { return }
    send?("edit", field.changedValue())
  }

  func textFieldShouldClear(_ textField: UITextField) -> Bool {
    guard let field = textField as? RouterSearchField else { return true }
    field.text = ""
    send?("edit", field.changedValue())
    return false
  }

  func textFieldDidBeginEditing(_ textField: UITextField) {
    send?("focus", true)
  }

  func textFieldDidEndEditing(_ textField: UITextField) {
    send?("focus", false)
  }

  func textFieldShouldReturn(_ textField: UITextField) -> Bool {
    guard textField.markedTextRange == nil else { return false }
    textField.resignFirstResponder()
    send?("submit", textField.text ?? "")
    return false
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    if !(control is UISwitch), control.frame != bounds {
      control.frame = bounds
    }
    scheduleSwitchRest(delay: 0.03)
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    scheduleSwitchRest(delay: 0.03)
  }


}

/// UIKit owns the text, IME marked range, clear action and selection. The
/// original Flutter pill stays outside this transparent native search field.
private final class RouterSearchField: UISearchTextField {
  private var desiredFocus = false
  private(set) var isSynchronizing = false
  private var generation: Int?
  private var revision = 0
  private var iconBytes: Data?
  private var maxLength = 256
  private let icon = UIImageView()

  override init(frame: CGRect) {
    super.init(frame: frame)
    accessibilityIdentifier = "mywrt.search"
    borderStyle = .none
    background = UIImage()
    backgroundColor = .clear
    returnKeyType = .search
    clearButtonMode = .always
    autocapitalizationType = .none
    let leading = UIView(frame: CGRect(x: 0, y: 0, width: 41, height: 44))
    icon.frame = CGRect(x: 12, y: 12, width: 20, height: 20)
    icon.contentMode = .scaleAspectFit
    leading.addSubview(icon)
    leading.isUserInteractionEnabled = false
    leftView = leading
    leftViewMode = .always
  }

  required init?(coder: NSCoder) { fatalError() }

  func configure(_ p: ControlProps) {
    let ack = p["ack"] as? Int ?? 0
    let nextGeneration = p["generation"] as? Int ?? 0
    let external = generation != nextGeneration
    if external { generation = nextGeneration; revision = ack }
    // An explicit Flutter controller edit supersedes an old edit generation.
    // Ordinary acknowledgments cannot overwrite a rapid local edit or marked
    // text that has not yet made the Flutter round trip.
    if external || ack >= revision {
      revision = ack
      let requested = p["text"] as? String ?? ""
      if text != requested {
        isSynchronizing = true
        defer { isSynchronizing = false }
        if external && markedTextRange != nil { unmarkText() }
        text = requested
        if let end = position(from: beginningOfDocument, offset: requested.utf16.count) {
          selectedTextRange = textRange(from: end, to: end)
        }
      }
    }
    maxLength = max(1, p["maxLength"] as? Int ?? 256)
    let size = p.number("font", 17)
    let nextFont = UIFont.systemFont(ofSize: size)
    if font != nextFont {
      font = nextFont
      defaultTextAttributes[.kern] = size * 0.025
    }
    let ink = p.color("ink")
    if textColor != ink { textColor = ink }
    let keyboard: UIKeyboardAppearance = p.flag("dark") ? .dark : .light
    if keyboardAppearance != keyboard { keyboardAppearance = keyboard }
    let correction: UITextAutocorrectionType = p.flag("autocorrect", true) ? .yes : .no
    if autocorrectionType != correction { autocorrectionType = correction }
    let spelling: UITextSpellCheckingType = p.flag("autocorrect", true) ? .yes : .no
    if spellCheckingType != spelling { spellCheckingType = spelling }
    let alignment: NSTextAlignment = p.flag("rtl") ? .right : .left
    if textAlignment != alignment { textAlignment = alignment }
    let hint = NSAttributedString(string: p["hint"] as? String ?? "",
      attributes: [.foregroundColor: p.color("hintInk"), .font: nextFont])
    if attributedPlaceholder != hint { attributedPlaceholder = hint }
    let bytes = (p["icon"] as? FlutterStandardTypedData)?.data
    if bytes != iconBytes {
      iconBytes = bytes
      icon.image = glyph(p["icon"], size: 20)
    }
    icon.tintColor = p.color("hintInk")
    desiredFocus = p.flag("focus")
    syncFocus()
    setNeedsLayout()
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    // Flutter may attach the native view before UIKit finishes its first layout.
    // Retry the requested focus on the next main runloop if needed.
    syncFocus()
    if window != nil && desiredFocus && !isFirstResponder {
      DispatchQueue.main.async { [weak self] in self?.syncFocus() }
    }
  }

  private func syncFocus() {
    guard window != nil else { return }
    if desiredFocus && !isFirstResponder { becomeFirstResponder() }
    if !desiredFocus && isFirstResponder { resignFirstResponder() }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    if let leading = leftView {
      icon.center = CGPoint(x: effectiveUserInterfaceLayoutDirection == .rightToLeft ? 19 : 22,
                            y: leading.bounds.midY)
    }
  }

  override func leftViewRect(forBounds bounds: CGRect) -> CGRect {
    CGRect(x: effectiveUserInterfaceLayoutDirection == .rightToLeft ? bounds.width - 41 : 0,
           y: 0, width: 41, height: bounds.height)
  }

  override func clearButtonRect(forBounds bounds: CGRect) -> CGRect {
    let x: CGFloat = effectiveUserInterfaceLayoutDirection == .rightToLeft ? 12.5 : bounds.width - 36.5
    return CGRect(x: x, y: bounds.midY - 12, width: 24, height: 24)
  }

  private func fieldRect(_ bounds: CGRect) -> CGRect {
    let trailing: CGFloat = (text ?? "").isEmpty ? 12 : 49
    let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
    return CGRect(x: rtl ? trailing : 41, y: 0,
                  width: max(0, bounds.width - 41 - trailing), height: bounds.height)
  }

  override func textRect(forBounds bounds: CGRect) -> CGRect { fieldRect(bounds) }
  override func editingRect(forBounds bounds: CGRect) -> CGRect { fieldRect(bounds) }
  override func placeholderRect(forBounds bounds: CGRect) -> CGRect { fieldRect(bounds) }

  func changedValue() -> ControlProps {
    if markedTextRange == nil, let text, text.count > maxLength {
      self.text = String(text.prefix(maxLength))
      selectedTextRange = textRange(from: endOfDocument, to: endOfDocument)
    }
    revision += 1
    var result: ControlProps = ["text": text ?? "", "revision": revision, "generation": generation ?? 0]
    if let range = selectedTextRange {
      result["start"] = offset(from: beginningOfDocument, to: range.start)
      result["end"] = offset(from: beginningOfDocument, to: range.end)
    }
    if let marked = markedTextRange {
      result["markedStart"] = offset(from: beginningOfDocument, to: marked.start)
      result["markedEnd"] = offset(from: beginningOfDocument, to: marked.end)
    }
    return result
  }
}

/// The system segmented control owns selection, accessibility and tracking.
/// Keep the original themed palette and Flutter slot, not a recreated thumb.
private final class RouterSegmentedControl: UISegmentedControl {
  private var lastLabels: [String] = []
  private var lastTint: UIColor?
  private var lastInk: UIColor?
  private var lastSelectedInk: UIColor?
  private var lastTrack: UIColor?
  private var lastFont: CGFloat = 0

  func configure(_ p: ControlProps) {
    accessibilityIdentifier = "mywrt.segmented"
    apportionsSegmentWidthsByContent = false
    let labels = p["labels"] as? [String] ?? []
    if labels.count != numberOfSegments {
      removeAllSegments()
      for (index, label) in labels.enumerated() {
        insertSegment(withTitle: label, at: index, animated: false)
      }
    } else if labels != lastLabels {
      for (index, label) in labels.enumerated() where titleForSegment(at: index) != label {
        setTitle(label, forSegmentAt: index)
      }
    }
    lastLabels = labels
    let tint = p.color("tint")
    let track = p.color("track")
    let ink = p.color("ink")
    let selectedInk = p.color("selectedInk")
    let font = p.number("font", 15)
    if lastTint != tint { selectedSegmentTintColor = tint; lastTint = tint }
    if lastTrack != track { backgroundColor = track; lastTrack = track }
    if lastInk != ink || lastSelectedInk != selectedInk || lastFont != font {
      setTitleTextAttributes([.font: UIFont.systemFont(ofSize: font), .foregroundColor: ink], for: .normal)
      setTitleTextAttributes([.font: UIFont.systemFont(ofSize: font, weight: .medium), .foregroundColor: selectedInk], for: .selected)
      lastFont = font
      lastInk = ink
      lastSelectedInk = selectedInk
    }
    let requested = p["index"] as? Int ?? UISegmentedControl.noSegment
    let index = labels.indices.contains(requested) ? requested : UISegmentedControl.noSegment
    if selectedSegmentIndex != index { selectedSegmentIndex = index }
  }
}

private final class RouterPathField: UITextField {
  var inset: CGFloat = 0
  private var needsAutofocus = true

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if needsAutofocus, window != nil {
      needsAutofocus = false
      becomeFirstResponder()
    }
  }

  override func textRect(forBounds bounds: CGRect) -> CGRect {
    bounds.insetBy(dx: inset, dy: 0)
  }

  override func editingRect(forBounds bounds: CGRect) -> CGRect {
    textRect(forBounds: bounds)
  }
}

private protocol RouterMenuSource: AnyObject {
  var loadMenu: ((@escaping ([ControlProps]) -> Void) -> Void)? { get set }
}

private final class RouterToolbar: UIView, RouterMenuSource {
  private let material = UIVisualEffectView()
  private var panes: [UIVisualEffectView] = []
  private var buttons: [RouterButton] = []
  private var groups: [Int] = []
  private var buttonGroups: [Int] = []
  private var activeButton: Int?
  private var menuButton: Int?
  private var pressedButton: Int?
  var isAtRest: Bool { activeButton == nil && menuButton == nil && pressedButton == nil }
  private var side: CGFloat = 44
  private var margin: CGFloat = 8
  private var gap: CGFloat = 8
  private var reduceMotion = false
  private var useGlass = false
  var send: ((String, Int) -> Void)?
  var loadMenu: ((@escaping ([ControlProps]) -> Void) -> Void)?

  override init(frame: CGRect) {
    super.init(frame: frame)
    addSubview(material)
  }

  required init?(coder: NSCoder) { fatalError() }

  func configure(_ props: ControlProps) {
    let items = props["buttons"] as? [ControlProps] ?? []
    let grouping = props["groups"] as? [Int] ?? []
    guard grouping.allSatisfy({ $0 > 0 }), grouping.reduce(0, +) == items.count else { return }
    let glass = props.flag("glass")
    let rebuild = grouping != groups || glass != useGlass
    groups = grouping
    useGlass = glass
    reduceMotion = props.flag("reduce")
    side = props.number("side", 44)
    margin = props.number("margin", 8)
    gap = props.number("gap", 8)

    if rebuild {
      panes.forEach { $0.removeFromSuperview() }
      buttons.forEach { $0.removeFromSuperview() }
      panes = []
      buttons = []
      buttonGroups = []
      activeButton = nil
      menuButton = nil
      pressedButton = nil
      if #available(iOS 26, *), glass {
        let container = UIGlassContainerEffect()
        container.spacing = gap - 1
        material.effect = container
      } else {
        material.effect = nil
      }
      for (group, count) in grouping.enumerated() {
        let pane = UIVisualEffectView()
        pane.isUserInteractionEnabled = false
        if #available(iOS 26, *), glass {
          let effect = UIGlassEffect(style: .regular)
          effect.isInteractive = true
          pane.effect = effect
          pane.cornerConfiguration = .capsule()
        } else {
          pane.layer.cornerRadius = side / 2
          pane.layer.cornerCurve = .continuous
        }
        panes.append(pane)
        material.contentView.addSubview(pane)
        for _ in 0..<count {
          // Only singleton toolbar actions can own a glass menu preview.
          // Ordinary row buttons must not implement UIKit's optional
          // preview delegate selectors.
          let button: RouterButton = count == 1 ? RouterGlassMenuButton() : RouterButton()
          button.tag = buttons.count
          button.addTarget(self, action: #selector(pressDown), for: [.touchDown, .touchDragEnter])
          button.addTarget(self, action: #selector(pressEnd), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
          button.addTarget(self, action: #selector(activate), for: .primaryActionTriggered)
          button.loadMenu = { [weak self] completion in
            guard let load = self?.loadMenu else { return completion([]) }
            load(completion)
          }
          button.action = { [weak self] id in self?.send?("menu", id) }
          button.menuVisibility = { [weak self, weak button] visible, animator in
            guard let self, let button,
                  self.buttons.indices.contains(button.tag),
                  self.buttons[button.tag] === button else { return }
            self.menuButton = visible ? button.tag : nil
            self.pressedButton = nil
            // The menu grows across its siblings. Clear their glass AND
            // independently hosted glyphs before the first menu row reaches
            // them. UIKit drives the preview of the source pane itself.
            let pane = self.panes[self.buttonGroups[button.tag]]
            let neighbours = self.panes.filter { $0 !== pane }
            let glyphs = self.buttons.filter {
              $0 !== button && $0.superview === self.material.contentView
            }
            let alpha: CGFloat = visible ? 0 : 1
            UIView.animate(withDuration: self.reduceMotion ? 0 : 0.10,
                           delay: visible || self.reduceMotion ? 0 : 0.12,
                           options: [.beginFromCurrentState, .curveEaseOut, .allowUserInteraction]) {
              neighbours.forEach { $0.alpha = alpha }
              glyphs.forEach { $0.alpha = alpha }
            }
            let changes = {
              self.collapsePane()
              // A targeted preview already controls its source pane. A
              // second alpha animation leaves two glass contours on return.
              if (button as? RouterGlassMenuButton)?.menuGlassSource !== pane {
                pane.alpha = alpha
                button.alpha = alpha
              }
            }
            if let animator { animator.addAnimations(changes) }
            else { changes() }
          }
          buttons.append(button)
          buttonGroups.append(group)
          material.contentView.addSubview(button)
        }
      }
    }
    for (index, item) in items.enumerated() {
      let button = buttons[index]
      button.configure(item, reduceMotion: reduceMotion)
      // The singleton menu's complete native glass (including its glyph)
      // is the UIKit targeted preview source. Keep it in the same pane
      // before, during and after the menu interaction.
      let group = buttonGroups[index]
      let pane = panes[group]
      let isGlassSource = glass && groups[group] == 1 && item.flag("menu")
      if isGlassSource {
        let source = pane.contentView
        if button.superview !== source {
          pane.isUserInteractionEnabled = true
          source.addSubview(button)
        }
        (button as? RouterGlassMenuButton)?.menuGlassSource = pane
      } else {
        if button.superview !== material.contentView {
          material.contentView.addSubview(button)
          pane.isUserInteractionEnabled = false
        }
        (button as? RouterGlassMenuButton)?.menuGlassSource = nil
      }
      let enabled = item.flag("enabled")
      if button.isEnabled != enabled { button.isEnabled = enabled }
      let label = item["label"] as? String
      if button.accessibilityLabel != label { button.accessibilityLabel = label }
    }
    var firstButton = 0
    for (index, pane) in panes.enumerated() {
      let single = groups[index] == 1
      let selected = single && items[firstButton].flag("selected")
      firstButton += groups[index]
      if #available(iOS 26, *), glass {
        let effect = pane.effect as? UIGlassEffect
        let tint = selected ? props.color("tint") : nil
        if effect?.tintColor != tint {
          let updated = UIGlassEffect(style: .regular)
          updated.isInteractive = true
          updated.tintColor = tint
          pane.effect = updated
        }
      } else {
        pane.backgroundColor = props.color(selected ? "tint" : "fill")
      }
    }
    setNeedsLayout()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    if material.frame != bounds { material.frame = bounds }
    let rtl = effectiveUserInterfaceLayoutDirection == .rightToLeft
    func place(_ view: UIView, x: CGFloat, width: CGFloat) {
      let targetBounds = CGRect(x: 0, y: 0, width: width, height: side)
      let targetCenter = CGPoint(x: rtl ? bounds.width - x - width / 2 : x + width / 2, y: bounds.midY)
      if view.bounds != targetBounds { view.bounds = targetBounds }
      if view.center != targetCenter { view.center = targetCenter }
    }
    var x = margin
    var index = 0
    for (group, count) in groups.enumerated() {
      let width = side * CGFloat(count)
      place(panes[group], x: x, width: width)
      for position in 0..<count {
        let button = buttons[index]
        if button.superview === panes[group].contentView {
          let frame = CGRect(origin: .zero, size: panes[group].bounds.size)
          if button.frame != frame { button.frame = frame }
        } else {
          place(button, x: x + side * CGFloat(position), width: side)
        }
        index += 1
      }
      x += width + gap
    }
  }

  @objc private func pressDown(_ button: RouterButton) {
    guard !reduceMotion else { return }
    pressedButton = button.tag
    UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
      self.expandPane(for: button)
    }
  }

  private func expandPane(for button: UIButton) {
    guard !reduceMotion, activeButton != button.tag, buttonGroups.indices.contains(button.tag) else { return }
    collapsePane()
    activeButton = button.tag
    let pane = panes[buttonGroups[button.tag]]
    let growth = 1 + min(14, margin * 2) / max(1, pane.bounds.width)
    pane.transform = CGAffineTransform(scaleX: growth, y: 1.14)
  }

  @objc private func pressEnd(_ button: UIButton) {
    guard pressedButton == button.tag, menuButton != button.tag else { return }
    // Clear tracking synchronously: a completion from an earlier drag exit
    // must not reset the next drag-enter or a rapid press of the same button.
    pressedButton = nil
    UIView.animate(withDuration: 0.24, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
      self.collapsePane()
    }
  }

  private func collapsePane() {
    guard let activeButton else { return }
    self.activeButton = nil
    panes[buttonGroups[activeButton]].transform = .identity
  }

  @objc private func activate(_ button: UIButton) {
    guard let button = button as? RouterButton, !button.showsMenuAsPrimaryAction else { return }
    button.spinOnce()
    send?("press", button.tag)
  }
}

private class RouterButton: UIButton, RouterMenuSource {
  var action: ((Int) -> Void)?
  var menuVisibility: ((Bool, UIContextMenuInteractionAnimating?) -> Void)?
  var loadMenu: ((@escaping ([ControlProps]) -> Void) -> Void)?
  private var refresh = false
  private var iconData: Data?
  private var iconSize: CGFloat = 0
  private var indicator: UIActivityIndicatorView?
  override func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction,
    willDisplayMenuFor configuration: UIContextMenuConfiguration,
    animator: UIContextMenuInteractionAnimating?
  ) {
    super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
    menuVisibility?(true, animator)
  }

  override func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction,
    willEndFor configuration: UIContextMenuConfiguration,
    animator: UIContextMenuInteractionAnimating?
  ) {
    super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
    menuVisibility?(false, animator)
  }

  func configure(_ p: ControlProps, reduceMotion: Bool) {
    let size = p.number("iconSize", 20)
    let loading = p.flag("loading")
    let data = loading ? nil : (p["icon"] as? FlutterStandardTypedData)?.data
    if size != iconSize || data != iconData {
      iconSize = size
      iconData = data
      let image = loading ? nil : glyph(p["icon"], size: size)
      setImage(image, for: .normal)
    }
    let ink = p.color("ink")
    if tintColor != ink { tintColor = ink }
    if loading {
      if indicator == nil {
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.center = CGPoint(x: bounds.midX, y: bounds.midY)
        spinner.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin, .flexibleTopMargin, .flexibleBottomMargin]
        addSubview(spinner)
        indicator = spinner
      }
      indicator?.color = tintColor
      indicator?.startAnimating()
    } else {
      indicator?.stopAnimating()
    }
    accessibilityTraits = p.flag("selected") ? [.button, .selected] : .button
    refresh = p.flag("refresh") && !reduceMotion
    if refresh && p.flag("spin") {
      if imageView?.layer.animation(forKey: "busy") == nil { spin(repeating: true) }
    } else {
      imageView?.layer.removeAnimation(forKey: "busy")
    }
    let hasMenu = p.flag("menu")
    accessibilityIdentifier = hasMenu ? "mywrt.toolbar.menu" : "mywrt.toolbar.action"
    guard hasMenu != showsMenuAsPrimaryAction else { return }
    if hasMenu {
      if #available(iOS 16, *) { preferredMenuElementOrder = .fixed }
      let deferred = UIDeferredMenuElement.uncached { [weak self] complete in
        guard let load = self?.loadMenu else { return complete([]) }
        load { [weak self] items in complete(self?.elements(items) ?? []) }
      }
      menu = UIMenu(children: [deferred])
    } else {
      menu = nil
    }
    showsMenuAsPrimaryAction = hasMenu
  }

  func spinOnce() {
    if refresh && imageView?.layer.animation(forKey: "busy") == nil { spin(repeating: false) }
  }

  private func spin(repeating: Bool) {
    let spin = CABasicAnimation(keyPath: "transform.rotation.z")
    spin.toValue = Double.pi * 2
    spin.duration = 0.85
    spin.repeatCount = repeating ? .infinity : 1
    if repeating { imageView?.layer.removeAnimation(forKey: "tap") }
    imageView?.layer.add(spin, forKey: repeating ? "busy" : "tap")
  }

  func elements(_ items: [ControlProps]) -> [UIMenuElement] {
    var sections: [UIMenuElement] = []
    var group: [UIMenuElement] = []
    var heading = ""
    func flush() {
      if !group.isEmpty {
        sections.append(UIMenu(title: heading, options: .displayInline, children: group))
        group.removeAll()
      }
    }
    for item in items {
      if let title = item["section"] as? String { flush(); heading = title }
      let title = item["title"] as? String ?? ""
      let image = glyph(item["icon"], size: 20)
      if let sub = item["children"] as? [ControlProps], !sub.isEmpty {
        group.append(UIMenu(title: title, image: image, children: elements(sub)))
        continue
      }
      let id = item["id"] as? Int ?? -1
      var attributes: UIMenuElement.Attributes = []
      if item.flag("danger") { attributes.insert(.destructive) }
      if !item.flag("enabled") { attributes.insert(.disabled) }
      if #available(iOS 16, *), item.flag("keep") { attributes.insert(.keepsMenuPresented) }
      let command = UIAction(title: title, image: image, attributes: attributes,
        state: item.flag("checked") ? .on : .off) { [weak self] _ in self?.action?(id) }
      if #available(iOS 16, *) { command.subtitle = item["subtitle"] as? String }
      group.append(command)
    }
    flush()
    return sections
  }
}

/// Only native singleton toolbar menu buttons own the optional preview
/// delegate. This keeps row buttons on UIKit's unmodified default path.
private final class RouterGlassMenuButton: RouterButton {
  weak var menuGlassSource: UIVisualEffectView?

  private func glassPreview() -> UITargetedPreview? {
    guard let source = menuGlassSource, source.window != nil else { return nil }
    let params = UIPreviewParameters()
    params.backgroundColor = .clear
    params.visiblePath = UIBezierPath(roundedRect: source.bounds,
                                    cornerRadius: source.bounds.height / 2)
    return UITargetedPreview(view: source, parameters: params)
  }

  @available(iOS 16.0, *)
  override func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction,
    configuration: UIContextMenuConfiguration,
    highlightPreviewForItemWithIdentifier identifier: NSCopying
  ) -> UITargetedPreview? {
    // UIKit declares this delegate optional. UIButton has no superclass
    // implementation to call; nil asks UIKit for its ordinary preview.
    glassPreview()
  }

  @available(iOS 16.0, *)
  override func contextMenuInteraction(
    _ interaction: UIContextMenuInteraction,
    configuration: UIContextMenuConfiguration,
    dismissalPreviewForItemWithIdentifier identifier: NSCopying
  ) -> UITargetedPreview? {
    glassPreview()
  }

}

/// A single temporary menu source, created after Flutter resolves a long press.
/// Scrolling, hit testing and rendering the row remain with the original list.
final class RouterRowMenu {
  private var anchor: RouterButton?
  private var token: Int?
  private var reply: FlutterResult?

  func present(in view: UIView, args: ControlProps, result: @escaping FlutterResult) {
    guard #available(iOS 17.4, *) else { return result(-1) }
    guard anchor == nil, view.window != nil, let id = args["token"] as? Int,
          let items = args["items"] as? [ControlProps], !items.isEmpty else { return result(nil) }
    let rect = CGRect(x: args.number("x") - 1, y: args.number("y"),
                      width: 2, height: args.number("height")).intersection(view.bounds)
    guard !rect.isEmpty else { return result(nil) }
    // A pull-down menu grows over its source. Use the edge facing the
    // larger free area so that the touched row stays readable.
    let y = rect.midY > view.bounds.midY ? rect.minY - 8 : rect.maxY + 6
    let button = RouterButton(frame: CGRect(x: rect.minX, y: y, width: 2, height: 2))
    button.preferredMenuElementOrder = .fixed
    button.isAccessibilityElement = false
    button.overrideUserInterfaceStyle = args.flag("dark") ? .dark : .light
    button.action = { [weak self] index in self?.finish(id, selection: index) }
    button.menuVisibility = { [weak self] visible, animator in
      guard !visible else { return }
      let complete: () -> Void = { [weak self] in self?.finish(id, selection: nil) }
      if let animator { animator.addCompletion(complete) }
      else { DispatchQueue.main.async(execute: complete) }
    }
    button.menu = UIMenu(children: button.elements(items))
    button.showsMenuAsPrimaryAction = true
    anchor = button
    token = id
    reply = result
    view.addSubview(button)
    button.performPrimaryAction()
    if !button.isHeld { finish(id, selection: -1) }
  }

  func dismiss(token: Int?) {
    guard let token, token == self.token else { return }
    anchor?.contextMenuInteraction?.dismissMenu()
    finish(token, selection: nil)
  }

  private func finish(_ id: Int, selection: Int?) {
    guard token == id else { return }
    let result = reply
    reply = nil
    token = nil
    anchor?.removeFromSuperview()
    anchor = nil
    result?(selection)
  }
}
