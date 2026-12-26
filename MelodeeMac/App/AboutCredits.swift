//
//  AboutCredits.swift
//  Melodee
//

import AppKit

/// Lists the attributions in the About window.
enum AboutCredits {

    static func make() -> NSAttributedString {
        let credits = NSMutableAttributedString()
        let headingAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor
        ]
        let bodyAttributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize - 1),
            .foregroundColor: NSColor.secondaryLabelColor
        ]
        for (index, dependency) in Attribution.all.enumerated() {
            let separator = index == 0 ? "" : "\n\n"
            credits.append(NSAttributedString(string: separator + dependency.name + "\n", attributes: headingAttributes))
            credits.append(NSAttributedString(string: dependency.licenseText, attributes: bodyAttributes))
        }
        return credits
    }
}
