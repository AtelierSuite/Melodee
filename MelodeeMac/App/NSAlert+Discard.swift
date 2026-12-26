//
//  NSAlert+Discard.swift
//  Melodee
//

import AppKit

extension NSAlert {

    static func confirmDiscardingChanges(in window: NSWindow, onDiscard: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = MacText.shared("Shared.DiscardChanges.Title")
        alert.addButton(withTitle: MacText.shared("Shared.DiscardChanges")).hasDestructiveAction = true
        alert.addButton(withTitle: MacText.shared("Shared.Cancel"))
        alert.beginSheetModal(for: window) { response in
            if response == .alertFirstButtonReturn {
                onDiscard()
            }
        }
    }
}
