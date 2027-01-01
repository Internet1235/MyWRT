import Flutter
import LinkPresentation
import UIKit
import UniformTypeIdentifiers

/// Supply local preview metadata without exposing the SSID in the share title.
final class WifiCodeItem: NSObject, UIActivityItemSource {
  let image: UIImage
  let title: String

  init(image: UIImage, title: String) {
    self.image = image
    self.title = title
  }

  func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
    image
  }

  func activityViewController(_ activityViewController: UIActivityViewController,
                              itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
    image
  }

  func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
    let metadata = LPLinkMetadata()
    metadata.title = title
    metadata.iconProvider = NSItemProvider(object: image)
    metadata.imageProvider = metadata.iconProvider
    return metadata
  }
}

final class RouterBridge: NSObject, FlutterPlugin, UIDocumentPickerDelegate {
  private let registrar: FlutterPluginRegistrar
  private let defaults = UserDefaults.standard
  private let prefix = "mywrt.prefs."
  private let credentials: RouterCredentials
  private let storage = DispatchQueue(label: "mywrt.storage", qos: .userInitiated)
  private let files = FileManager.default
  private let rowMenu = RouterRowMenu()
  private var pending: FlutterResult?
  private var exportDirectory: URL?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "maofan_router/prefs", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(RouterBridge(registrar: registrar), channel: channel)
  }

  private init(registrar: FlutterPluginRegistrar) {
    self.registrar = registrar
    // Keychain items can outlive an uninstall. A new install must never reuse a prior password.
    let installID = UserDefaults.standard.string(forKey: "mywrt.installID") ?? UUID().uuidString
    UserDefaults.standard.set(installID, forKey: "mywrt.installID")
    credentials = RouterCredentials(service: "\(Bundle.main.bundleIdentifier!).router.\(installID)")
    super.init()
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let invalid = FlutterError(code: "ARG", message: "Invalid argument", details: nil)
    switch call.method {
    case "showRowMenu":
      guard let source = registrar.viewController?.viewIfLoaded else { return result(nil) }
      rowMenu.present(in: source, args: args, result: result)
    case "dismissRowMenu":
      rowMenu.dismiss(token: args["token"] as? Int)
      result(nil)
    case "prepareNativeSheet":
      let host = registrar.viewController?.viewIfLoaded?.window?.rootViewController as? RouterSheetRoot
      result(host?.prepareSheet() ?? false)
    case "presentNativeSheet":
      let host = registrar.viewController?.viewIfLoaded?.window?.rootViewController as? RouterSheetRoot
      guard let host, let fractions = args["detents"] as? [Double], !fractions.isEmpty,
            fractions.allSatisfy({ $0.isFinite && $0 > 0 && $0 <= 1 }) else { return result(false) }
      host.presentSheet(fractions: fractions, dark: args.flag("dark"), result: result)
    case "dismissNativeSheet", "revealNativeSheetSource":
      let host = registrar.viewController?.viewIfLoaded?.window?.rootViewController as? RouterSheetRoot
      if call.method == "dismissNativeSheet" { host?.dismissSheet() }
      else { host?.revealPage() }
      result(nil)
    case "displayCornerRadius":
      // A window's own effective radius can be zero. Resolve a concentric
      // view against the root controller at full size before reading it.
      guard #available(iOS 26.0, *), let root = registrar.viewController?.viewIfLoaded,
            root.window != nil, !root.bounds.isEmpty else { return result(nil) }
      let probe = UIView(frame: root.bounds)
      probe.isUserInteractionEnabled = false
      probe.layer.cornerCurve = .continuous
      probe.cornerConfiguration = .corners(radius: .containerConcentric())
      root.addSubview(probe)
      defer { probe.removeFromSuperview() }
      probe.setNeedsLayout()
      probe.layoutIfNeeded()
      result(Double(probe.effectiveRadius(corner: .bottomLeft)))
    case "alert":
      guard let title = args["title"] as? String,
            let cancel = args["cancel"] as? String,
            let confirm = args["confirm"] as? String else { return result(invalid) }
      guard pending == nil, let presenter = registrar.viewController,
            presenter.viewIfLoaded?.window != nil, presenter.presentedViewController == nil
      else { return result(false) }
      let alert = UIAlertController(title: title, message: args["message"] as? String, preferredStyle: .alert)
      alert.overrideUserInterfaceStyle = args.flag("dark") ? .dark : .light
      alert.addAction(UIAlertAction(title: cancel, style: .cancel) { _ in result(false) })
      alert.addAction(UIAlertAction(title: confirm, style: args.flag("destructive") ? .destructive : .default) { _ in result(true) })
      presenter.present(alert, animated: true)
    case "getPackageInfo":
      let info = Bundle.main.infoDictionary ?? [:]
      let systemVersion = info["CFBundleShortVersionString"] as? String ?? ""
      // Apple's marketing version is restricted to three numeric components.
      // The shared GitHub release may additionally carry the Android date
      // and revision. Only show that label if it matches this binary's base.
      let release = info["MyWRTReleaseVersion"] as? String ?? systemVersion
      let versionName = release == systemVersion || release.hasPrefix(systemVersion + ".")
        ? release : systemVersion
      result([
        "versionName": versionName,
        "versionCode": Int(info["CFBundleVersion"] as? String ?? "") ?? 0,
        "packageName": Bundle.main.bundleIdentifier ?? "",
      ])
    case "openUrl":
      guard let raw = args["url"] as? String, let url = URL(string: raw),
            ["https", "http"].contains(url.scheme?.lowercased()), url.host != nil else {
        return result(false)
      }
      UIApplication.shared.open(url, options: [:]) { result($0) }
    case "shareWifiCode":
      guard let png = args["png"] as? FlutterStandardTypedData,
            let image = UIImage(data: png.data),
            let anchor = args["anchor"] as? [Double], anchor.count == 4,
            anchor.allSatisfy({ $0.isFinite }) else { return result(invalid) }
      guard pending == nil, let presenter = registrar.viewController,
            let view = presenter.viewIfLoaded, view.window != nil,
            presenter.presentedViewController == nil else {
        return result(FlutterError(code: "BUSY", message: "Cannot present share sheet", details: nil))
      }
      let rect = CGRect(x: anchor[0], y: anchor[1], width: anchor[2], height: anchor[3])
      let item = WifiCodeItem(image: image, title: args["title"] as? String ?? "Wi-Fi")
      let sheet = Self.shareSheet(item: item, source: view, anchor: rect)
      sheet.overrideUserInterfaceStyle = args["dark"] as? Bool == true ? .dark : .light
      pending = result
      sheet.completionWithItemsHandler = { [weak self] _, completed, _, error in
        if error != nil {
          self?.finish(FlutterError(code: "SHARE", message: "Sharing failed", details: nil))
        } else {
          self?.finish(completed)
        }
      }
      presenter.present(sheet, animated: true)
    case "saveDiagnostic":
      guard let path = args["srcPath"] as? String else { return result(invalid) }
      let source = URL(fileURLWithPath: path).resolvingSymlinksInPath()
      let name = source.lastPathComponent
      guard source.deletingLastPathComponent().standardizedFileURL.path == files.temporaryDirectory.resolvingSymlinksInPath().standardizedFileURL.path,
            name.range(of: #"^MyWRT_[0-9]+\.log$"#, options: .regularExpression) != nil
      else { return result(invalid) }
      storage.async { [files] in
        do {
          let docs = try files.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
          let folder = docs.appendingPathComponent("Downloads", isDirectory: true)
          try files.createDirectory(at: folder, withIntermediateDirectories: true)
          try files.moveItem(at: source, to: folder.appendingPathComponent(name))
          DispatchQueue.main.async { result("MyWRT/Downloads/" + name) }
        } catch {
          DispatchQueue.main.async { result(FlutterError(code: "DOWNLOADS", message: "Unable to save log", details: nil)) }
        }
      }
    case "pickFile", "saveFile":
      showPicker(export: call.method == "saveFile", args: args, result: result)
    case "getAll":
      var values: [String: Any] = [:]
      for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix(prefix) {
        values[String(key.dropFirst(prefix.count))] = value
      }
      result(values)
    case "setString", "setInt", "setBool", "remove":
      guard let key = args["key"] as? String else { return result(invalid) }
      if call.method == "remove" {
        defaults.removeObject(forKey: prefix + key)
      } else {
        guard let value = args["value"], value is String || value is NSNumber else {
          return result(invalid)
        }
        defaults.set(value, forKey: prefix + key)
      }
      result(nil)
    case "getAllSecrets", "setSecret", "removeSecret":
      let key = args["key"] as? String
      let value = args["value"] as? String
      guard call.method == "getAllSecrets" || key != nil,
            call.method != "setSecret" || value != nil else { return result(invalid) }
      storage.async { [credentials] in
        do {
          if call.method == "getAllSecrets" {
            let secrets = try credentials.readAll()
            DispatchQueue.main.async { result(secrets) }
          } else if let key {
            try credentials.write(call.method == "removeSecret" ? nil : value, for: key)
            DispatchQueue.main.async { result(nil) }
          }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "KEYCHAIN", message: "Keychain unavailable", details: (error as NSError).code))
          }
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  static func shareSheet(item: WifiCodeItem, source: UIView, anchor: CGRect) -> UIActivityViewController {
    let sheet = UIActivityViewController(activityItems: [item], applicationActivities: nil)
    if let popover = sheet.popoverPresentationController {
      popover.sourceView = source
      let visible = source.bounds.intersection(anchor)
      popover.sourceRect = visible.isEmpty
        ? CGRect(x: source.bounds.midX, y: source.bounds.midY, width: 1, height: 1)
        : visible
    }
    return sheet
  }

  static func importType(_ mime: String?) -> UTType {
    guard let mime, !mime.contains("*") else { return .data }
    return UTType(mimeType: mime) ?? .data
  }

  private func showPicker(export: Bool, args: [String: Any], result: @escaping FlutterResult) {
    guard pending == nil, let presenter = registrar.viewController,
          presenter.viewIfLoaded?.window != nil, presenter.presentedViewController == nil else {
      return result(FlutterError(code: "BUSY", message: "Cannot present document picker", details: nil))
    }
    let picker: UIDocumentPickerViewController
    if export {
      guard let path = args["srcPath"] as? String, let name = args["fileName"] as? String,
            !name.isEmpty, ![".", ".."].contains(name), !name.contains("/") else {
        return result(FlutterError(code: "ARG", message: "Invalid file name", details: nil))
      }
      let source = URL(fileURLWithPath: path).resolvingSymlinksInPath()
      let temp = files.temporaryDirectory.resolvingSymlinksInPath()
      guard source.path.hasPrefix(temp.path + "/"),
            (try? source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
        return result(FlutterError(code: "ARG", message: "Expected a temporary file", details: nil))
      }
      let folder = temp.appendingPathComponent(UUID().uuidString, isDirectory: true)
      let target = folder.appendingPathComponent(name)
      do {
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        // Both URLs are in our temporary directory. A hard link avoids duplicating large downloads.
        try files.linkItem(at: source, to: target)
        exportDirectory = folder
        picker = UIDocumentPickerViewController(forExporting: [target], asCopy: true)
      } catch {
        try? files.removeItem(at: folder)
        return result(FlutterError(code: "FILE", message: "Unable to stage export", details: nil))
      }
    } else {
      let type = Self.importType(args["mimeType"] as? String)
      picker = UIDocumentPickerViewController(forOpeningContentTypes: [type], asCopy: true)
    }
    pending = result
    picker.delegate = self
    presenter.present(picker, animated: true)
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    finish(exportDirectory == nil ? nil : false)
  }

  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let url = urls.first else { return documentPickerWasCancelled(controller) }
    if exportDirectory != nil { return finish(true) }
    // asCopy gives us a sandbox copy. Dart callers may delete it after reading.
    do {
      let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
      guard info.isRegularFile == true else { throw CocoaError(.fileReadUnknown) }
      try files.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
      finish(["path": url.path, "name": url.lastPathComponent, "size": info.fileSize ?? 0])
    } catch {
      finish(FlutterError(code: "FILE", message: "Cannot read document", details: nil))
    }
  }

  private func finish(_ value: Any?) {
    let reply = pending
    pending = nil
    if let directory = exportDirectory { try? files.removeItem(at: directory) }
    exportDirectory = nil
    reply?(value)
  }
}
