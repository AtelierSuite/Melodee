import SwiftUI

struct AttributionsSettingsPane: View {

    @Environment(\.openURL) private var openURL
    @State private var selection = Attribution.all.first?.name

    private var license: String {
        Attribution.all.first { $0.name == selection }?.licenseText ?? ""
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                List(Attribution.all, id: \.name, selection: $selection) { Text(verbatim: $0.name) }
                    .listStyle(.sidebar)
                    .scrollContentBackground(.hidden)
                    .background(.fill.quinary, in: .rect(cornerRadius: 10))
                    .frame(width: 200)
                ScrollView {
                    Text(verbatim: license)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
                .id(selection)
                .background(.fill.quinary, in: .rect(cornerRadius: 10))
            }
            Button {
                openURL(AppDelegate.sourceCodeURL)
            } label: {
                Label { Text(verbatim: "GitHub") } icon: { Image(systemName: "chevron.left.forwardslash.chevron.right") }
            }
        }
        .padding(20)
        .frame(width: 680, height: 440)
    }
}
