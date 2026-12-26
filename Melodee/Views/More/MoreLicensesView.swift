import SwiftUI

struct MoreLicensesView: View {
    @State private var expanded: Set<String> = []

    var body: some View {
        List {
            ForEach(Attribution.all) { dependency in
                DisclosureGroup(
                    isExpanded: Binding(
                        get: { expanded.contains(dependency.id) },
                        set: { isOn in
                            if isOn {
                                expanded.insert(dependency.id)
                            } else {
                                expanded.remove(dependency.id)
                            }
                        }
                    )
                ) {
                    Text(dependency.licenseText)
                        .font(.caption)
                        .monospaced()
                        .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Text(dependency.name)
                        .monospaced()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("More.Attributions")
        .navigationBarTitleDisplayMode(.inline)
    }
}
