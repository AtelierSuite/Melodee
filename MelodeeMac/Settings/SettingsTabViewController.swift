import AppKit
import SwiftUI

final class SettingsTabViewController: NSTabViewController {
    func addPane(_ title: String, symbol: String, _ content: some View) {
        let host = NSHostingController(rootView: content)
        host.sizingOptions = [.intrinsicContentSize, .preferredContentSize]
        host.title = title
        let item = NSTabViewItem(viewController: host)
        item.label = title
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        addTabViewItem(item)
    }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        guard let window = view.window, let pane = tabViewItem?.viewController else { return }
        resize(window, toFit: pane, animated: window.isVisible)
    }

    override func preferredContentSizeDidChange(for viewController: NSViewController) {
        guard let window = view.window, tabViewItems.indices.contains(selectedTabViewItemIndex),
              tabViewItems[selectedTabViewItemIndex].viewController === viewController else { return }
        resize(window, toFit: viewController, animated: window.isVisible)
    }

    func resize(_ window: NSWindow, toFit pane: NSViewController, animated: Bool) {
        let size = pane.view.fittingSize
        guard size.width > 0, size.height > 0 else { return }
        let content = window.contentRect(forFrameRect: window.frame)
        let target = NSRect(x: content.minX, y: content.maxY - size.height, width: size.width, height: size.height)
        window.setFrame(window.frameRect(forContentRect: target), display: true, animate: animated)
    }
}
