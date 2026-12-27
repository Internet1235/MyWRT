import Foundation
import LinkPresentation
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import Runner

struct RunnerTests {
  @Test func secretsAreScopedAndCanBeUpdatedAndRemoved() throws {
    let service = "mywrt.tests." + UUID().uuidString
    let store = RouterCredentials(service: service)
    let other = RouterCredentials(service: service + ".other")
    defer { try? store.write(nil, for: "key") }
    try store.write("测试🔑", for: "key")
    #expect(try store.readAll() == ["key": "测试🔑"])
    #expect(try other.readAll().isEmpty)
    try store.write("updated", for: "key")
    #expect(try store.readAll()["key"] == "updated")
    try store.write(nil, for: "key")
    try store.write(nil, for: "key")
    #expect(try store.readAll().isEmpty)
  }
}

extension RunnerTests {
  @Test func shortcutsUseStableTabIdentifiers() {
    #expect(RouterTab.allCases.map(\.rawValue) == ["home", "devices", "apps", "config"])
    for tab in RouterTab.allCases {
      #expect(RouterTab.shortcut(tab.shortcutType) == tab)
    }
    #expect(RouterTab.shortcut("unrelated.config") == nil)
  }

  @MainActor @Test func keyboardCommandsFollowLabelsWithoutDuplicates() {
    let controller = RouterViewController(project: nil, nibName: nil, bundle: nil)
    controller.configureTabs(["Home", "Devices", "Apps", "Config"])
    controller.configureTabs(["主页", "终端", "应用", "配置"])
    #expect(controller.tabCommands.map(\.input) == ["1", "2", "3", "4"])
    #expect(controller.tabCommands.last?.discoverabilityTitle == "配置")
    controller.configureTabs([])
    #expect(controller.tabCommands.isEmpty)
  }
}

extension RunnerTests {
  @MainActor @Test func onlyFlutterRelayHandlesStatusBarTaps() throws {
    let controller = RouterViewController(project: nil, nibName: nil, bundle: nil)
    let relay = try #require(controller.view.subviews.compactMap { $0 as? UIScrollView }
      .first(where: { $0.delegate === controller }))
    let sibling = UIScrollView()
    controller.view.addSubview(sibling)
    controller.configureStatusBarScrolling()
    #expect(relay.scrollsToTop)
    #expect(!sibling.scrollsToTop)
  }

  @MainActor @Test func snapshotCoverIsReversible() {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
    let cover = RouterSnapshotCover()
    let original = window.subviews
    cover.show(in: window)
    cover.show(in: window)
    #expect(window.subviews.count == original.count + 1)
    #expect(window.subviews.last?.frame == window.bounds)
    #expect((window.subviews.last as? UIVisualEffectView)?.effect is UIBlurEffect)
    #expect(window.subviews.last?.accessibilityElementsHidden == true)
    cover.hide()
    cover.hide()
    #expect(window.subviews == original)
  }

  @MainActor @Test func fileFiltersAcceptWildcardAndJSON() {
    #expect(RouterBridge.importType("*/*") == .data)
    #expect(RouterBridge.importType("application/json") == .json)
  }

  @MainActor @Test func shareSheetAnchorsToVisibleCode() {
    let source = UIView(frame: CGRect(x: 0, y: 0, width: 430, height: 932))
    let image = UIImage(systemName: "qrcode")!
    let rect = CGRect(x: 108, y: -20, width: 214, height: 214)
    let item = WifiCodeItem(image: image, title: "Wi-Fi QR code")
    let sheet = RouterBridge.shareSheet(item: item, source: source, anchor: rect)
    let metadata = item.activityViewControllerLinkMetadata(sheet)
    #expect(metadata?.title == "Wi-Fi QR code")
    #expect(metadata?.imageProvider != nil)
    #expect(sheet.popoverPresentationController?.sourceView === source)
    #expect(sheet.popoverPresentationController?.sourceRect == source.bounds.intersection(rect))
  }
}

extension RunnerTests {
  @MainActor @Test func systemTabBarKeepsSelectionInSync() throws {
    var props: ControlProps = ["kind": "dock", "labels": ["主页", "终端", "应用", "配置"], "index": 0]
    let host = RouterControlView(frame: CGRect(x: 0, y: 0, width: 390, height: 83), props: props)
    let bar = try #require(host.control as? UITabBar)
    let items = try #require(bar.items)
    #expect(items.map(\.tag) == [0, 1, 2, 3])
    #expect(bar.selectedItem === items.first)
    var events: [Int] = []
    host.send = { event, value in
      if event == "change", let index = value as? Int { events.append(index) }
    }
    props["index"] = 2
    props["labels"] = ["Home", "Devices", "Apps", "Config"]
    host.update(props)
    #expect(bar.selectedItem === items[2])
    #expect(bar.selectedItem?.title == "Apps")
    #expect(events.isEmpty)
    bar.delegate?.tabBar?(bar, didSelect: items[1])
    #expect(events == [1])
    props["labels"] = ["Overview", "Settings"]
    props["index"] = 1
    host.update(props)
    #expect(bar.items?.count == 2)
    #expect(bar.selectedItem?.title == "Settings")
  }
}
