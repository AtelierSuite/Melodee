//
//  VisualizerWindowController.swift
//  Melodee
//

import AppKit
import SwiftUI

@MainActor
final class VisualizerWindowController: NSWindowController, NSWindowDelegate {

    static let shared = VisualizerWindowController()

    private let player = MacServices.shared.player
    private let model = VisualizerModel()
    private var playerObserver: NSObjectProtocol?

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600),
            styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        window.backgroundColor = .black
        // Keep the native window controls and draggable toolbar over the artwork.
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.toolbarStyle = .unified
        window.title = MacText.shared("NowPlaying.Visualizer")
        window.contentMinSize = NSSize(width: 440, height: 340)
        window.center()
        window.setFrameAutosaveName("AudioVisualizer")
        super.init(window: window)
        window.delegate = self
        let host = NSHostingController(rootView: VisualizerView(model: model))
        host.sizingOptions = []
        window.contentViewController = host
        playerObserver = NotificationCenter.default.addObserver(
            forName: MacPlayer.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateFromPlayer()
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func present() {
        guard player.currentFile?.type == .audio else { return }
        model.showsVisualizer = true
        model.isChoosingStyle = false
        model.isShown = true
        updateFromPlayer()
        showWindow(nil)
    }

    private func updateFromPlayer() {
        guard model.isShown || window?.isMiniaturized == true else { return }
        guard player.currentFile?.type == .audio else {
            close()
            return
        }
        let metadata = player.metadata
        model.title = metadata?.title ?? MacText.string("NowPlaying.NotPlaying")
        model.subtitle = metadata?.subtitle ?? ""
        if model.artwork !== metadata?.artwork {
            model.artwork = metadata?.artwork
        }
        model.isPlaying = player.isPlaying
        model.isPlayingVideo = player.isPlayingVideo
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        model.isShown = false
        model.artwork = nil
    }

    func windowDidMiniaturize(_ notification: Notification) {
        model.isShown = false
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        model.isShown = true
        updateFromPlayer()
    }
}
