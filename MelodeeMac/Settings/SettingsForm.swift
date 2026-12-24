import SwiftUI

struct SettingsForm<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 18) { content() }
            .toggleStyle(.checkbox)
            .padding(.horizontal, 32)
            .padding(.vertical, 28)
            .frame(width: 600, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct SettingsRow<Content: View>: View {
    let label: String
    @ViewBuilder let content: () -> Content

    init(_ label: String, @ViewBuilder content: @escaping () -> Content) {
        self.label = label
        self.content = content
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .multilineTextAlignment(.trailing)
                .frame(width: 160, alignment: .trailing)
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct SettingsNote: View {
    let text: String
    var color = Color.secondary

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 360, alignment: .leading)
    }
}
