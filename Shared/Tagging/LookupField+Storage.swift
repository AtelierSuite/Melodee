import PreludeLookup
import SwiftUI

/// The fields to apply are stored as raw values, sorted and separated by commas.
extension LookupField {

    static let defaultStoredFields = defaultFields.map(\.rawValue).sorted().joined(separator: ",")

    static func fields(stored: String, availableIn detail: OnlineReleaseDetail?) -> Set<LookupField> {
        let fields = Set(stored.split(separator: ",").compactMap { LookupField(rawValue: String($0)) })
        guard let detail else { return fields }
        return fields.filter { $0.isAvailable(in: detail) }
    }
}

extension Binding where Value == String {

    func includes(_ field: LookupField) -> Binding<Bool> {
        Binding<Bool> {
            wrappedValue.split(separator: ",").contains { $0 == field.rawValue }
        } set: { isOn in
            var fields = Set(wrappedValue.split(separator: ",").map(String.init))
            if isOn {
                fields.insert(field.rawValue)
            } else {
                fields.remove(field.rawValue)
            }
            wrappedValue = fields.sorted().joined(separator: ",")
        }
    }
}
