import AppKit
import SwiftUI

extension NSWindow {
    func configurePlaybackAppearance() {
        backgroundColor = .black
        // Keep the native window controls and draggable toolbar over the artwork.
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        titlebarSeparatorStyle = .none
        toolbarStyle = .unified
    }
}

struct PlaybackBackdrop: View {
    let artwork: NSImage?
    var opacity: Double = 0.45

    var body: some View {
        Color.black
            .overlay {
                (artwork.map { Image(nsImage: $0) } ?? Image("Album.Generic"))
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 60)
                    .opacity(opacity)
            }
            .clipped()
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
