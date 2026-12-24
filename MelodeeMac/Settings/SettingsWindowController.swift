import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSWindowController {
    static let shared = SettingsWindowController()

    private init() {
        let tabs = SettingsTabViewController()
        tabs.tabStyle = .toolbar
        tabs.canPropagateSelectedChildViewControllerTitle = true
        tabs.transitionOptions = [.allowUserInteraction]
        tabs.addPane(MacText.string("Settings.General"), symbol: "gearshape", GeneralSettingsPane())
        tabs.addPane(MacText.string("Settings.MCP"), symbol: "cpu", MCPSettingsPane(server: .shared))
        tabs.addPane(MacText.string("Settings.Attributions"), symbol: "doc.text", AttributionsSettingsPane())
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        if let first = tabs.tabViewItems.first?.viewController { tabs.resize(window, toFit: first, animated: false) }
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}
