//
//  AboutCredits.swift
//  Melodee
//

import AppKit

/// An open source package or online service Melodee uses, listed when the app is built.
struct Attribution: Decodable {

    let name: String
    let licenseText: String

    static let all: [Attribution] = {
        guard let url = Bundle.main.url(forResource: "Licenses", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let list = try? PropertyListDecoder().decode([String: [Attribution]].self, from: data) else { return [] }
        return (list["dependencies"] ?? []).sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }()
}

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
