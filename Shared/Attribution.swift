import Foundation

/// An open source package or online service Melodee uses, listed when the app is built.
struct Attribution: Decodable, Identifiable {

    let name: String
    let licenseText: String

    var id: String { name }

    static let all: [Attribution] = {
        guard let url = Bundle.main.url(forResource: "Licenses", withExtension: "plist"),
              let data = try? Data(contentsOf: url),
              let list = try? PropertyListDecoder().decode([String: [Attribution]].self, from: data) else { return [] }
        return (list["dependencies"] ?? []).sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }()
}
