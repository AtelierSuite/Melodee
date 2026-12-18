import AppKit
import SwiftUI

@MainActor
final class LyricsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = LyricsWindowController()

    private let player = MacServices.shared.player
    private let lyrics = AudioLyrics()
    private lazy var host = NSHostingController(rootView: LyricsWindowView(lyrics: lyrics, artwork: nil))
    private var observer: NSObjectProtocol?

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 520),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: true)
        window.configurePlaybackAppearance()
        window.title = MacText.shared("Tag.Lyrics")
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.contentMinSize = NSSize(width: 310, height: 220)
        window.center()
        window.setFrameAutosaveName("AudioLyrics")
        super.init(window: window)
        window.delegate = self
        host.sizingOptions = []
        window.contentViewController = host
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func present() {
        guard player.currentFile?.type == .audio else { return }
        if observer == nil {
            observer = NotificationCenter.default.addObserver(
                forName: MacPlayer.didChangeNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
            refresh()
        }
        showWindow(nil)
    }

    private func refresh() {
        guard let file = player.currentFile, file.type == .audio else {
            close()
            return
        }
        let metadata = player.metadata
        if host.rootView.artwork !== metadata?.artwork {
            host.rootView.artwork = metadata?.artwork
        }
        lyrics.query = LyricsQuery(title: metadata?.taggedTitle, artist: metadata?.artist,
                                  album: metadata?.taggedAlbum, duration: player.playbackTime?.totalTime)
        lyrics.load(file.path, revision: metadata?.revision)
    }

    func windowWillClose(_ notification: Notification) {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        lyrics.query = nil
        lyrics.load(nil)
        host.rootView.artwork = nil
    }
}

private struct LyricsWindowView: View {
    let lyrics: AudioLyrics
    var artwork: NSImage?
    private let player = MacServices.shared.player

    var body: some View {
        AudioLyricsView(lyrics: lyrics, currentTime: { player.playbackTime?.currentTime ?? 0 },
                        seek: { player.seek(to: $0) })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Scroll views can draw into the transparent title bar. Only the artwork should.
            .mask {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.055),
                    .init(color: .black, location: 0.945),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
            .background { PlaybackBackdrop(artwork: artwork) }
            .environment(\.colorScheme, .dark)
    }
}
