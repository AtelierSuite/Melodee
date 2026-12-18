import AppKit
import SwiftUI

@MainActor
final class LyricsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = LyricsWindowController()

    private let player = MacServices.shared.player
    private let lyrics = AudioLyrics()
    private var observer: NSObjectProtocol?

    private init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 520),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: true)
        window.title = MacText.shared("Tag.Lyrics")
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.contentMinSize = NSSize(width: 310, height: 220)
        window.center()
        window.setFrameAutosaveName("AudioLyrics")
        super.init(window: window)
        window.delegate = self
        let content = AudioLyricsView(lyrics: lyrics, currentTime: { [player] in
            player.playbackTime?.currentTime ?? 0
        }, seek: { [player] in player.seek(to: $0) })
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        let host = NSHostingView(rootView: content)
        host.sizingOptions = []
        window.contentView = host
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
        window?.subtitle = [metadata?.title, metadata?.artist].compactMap { $0 }.joined(separator: " — ")
        lyrics.query = LyricsQuery(title: metadata?.taggedTitle, artist: metadata?.artist,
                                  album: metadata?.taggedAlbum, duration: player.playbackTime?.totalTime)
        lyrics.load(file.path, revision: metadata?.revision)
    }

    func windowWillClose(_ notification: Notification) {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        lyrics.query = nil
        lyrics.load(nil)
    }
}
