import SwiftUI

extension View {
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert("Alert.Error.Title", isPresented: Binding(get: { message.wrappedValue != nil },
                                                        set: { if !$0 { message.wrappedValue = nil } })) {
            Button("Shared.OK", role: .cancel) { }
        } message: {
            Text(verbatim: message.wrappedValue ?? "")
        }
    }
}
