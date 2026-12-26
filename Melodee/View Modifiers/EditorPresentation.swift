import SwiftUI

/// Presents an editor as a sheet, or full screen in wide windows such as on iPad so it gets the desktop layout.
/// The choice is kept until the editor closes, as switching when the window is resized would discard its edits.
struct EditorPresentationModifier<Item: Identifiable, Editor: View>: ViewModifier {

    @Binding var presentation: Item?
    var onDismiss: () -> Void = { }
    @ViewBuilder var editor: (Item) -> Editor

    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    @State private var sheetItem: Item?
    @State private var fullScreenItem: Item?

    func body(content: Content) -> some View {
        content
            .sheet(item: $sheetItem, onDismiss: didDismiss, content: editor)
            .fullScreenCover(item: $fullScreenItem, onDismiss: didDismiss, content: editor)
            .onChange(of: presentation?.id, initial: true) {
                if horizontalSizeClass == .regular {
                    fullScreenItem = presentation
                } else {
                    sheetItem = presentation
                }
            }
    }

    private func didDismiss() {
        presentation = nil
        onDismiss()
    }
}
