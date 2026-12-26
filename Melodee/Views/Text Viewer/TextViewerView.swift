import SwiftUI

struct TextViewerView: View {

    @Environment(NowPlayingBarManager.self) var nowPlayingBarManager: NowPlayingBarManager

    @State var file: FSFile
    @State var text: String = ""
    @State var isUnreadable: Bool = false

    var body: some View {
        TextEditor(text: .constant(text))
            .playbackBarContentInset()
            .overlay {
                if isUnreadable {
                    ContentUnavailableView("TextViewer.LoadFailed", systemImage: "doc.text")
                }
            }
            .navigationTitle(file.name)
            .onAppear {
                do {
                    // UTF-8 text is often valid Shift-JIS too, so try UTF-8 first
                    if let text = try? String(contentsOfFile: file.path, encoding: .utf8) {
                        self.text = text
                    } else {
                        self.text = try String(contentsOfFile: file.path, encoding: .shiftJIS)
                    }
                } catch {
                    isUnreadable = true
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                withAnimation(.easeOut) {
                    nowPlayingBarManager.isKeyboardShowing = true
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                withAnimation(.easeOut) {
                    nowPlayingBarManager.isKeyboardShowing = false
                }
            }
    }
}
