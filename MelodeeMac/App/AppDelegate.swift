//
//  AppDelegate.swift
//  Melodee
//

import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    static let sourceCodeURL = URL(string: "https://github.com/AtelierSuite/Melodee")!

    private var mainWindowController: MainWindowController?
    private let player = MacServices.shared.player
    private var videoWindowController: VideoWindowController?
    private var subtitleEditorWindows: [String: SubtitleEditorWindowController] = [:]

    @objc func showLyrics(_ sender: Any?) {
        LyricsWindowController.shared.present()
    }

    @objc func showVisualizer(_ sender: Any?) {
        VisualizerWindowController.shared.present()
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        #if DEBUG && ATELIER_SCREENSHOTS && os(macOS)
        ScreenshotWindow.listen()
        #endif
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.mainMenu = MainMenuBuilder.build()
        #if !(DEBUG && ATELIER_SCREENSHOTS)
        SiriLibraryStore.shared.configure(
            fileManager: MacServices.shared.fileManager,
            externalFolders: MacServices.shared.externalFolders
        )
        if #available(macOS 27.3, *) {
            MelodeeMacSiriBridge.shared.register()
            SiriLibraryStore.shared.scheduleReindex()
            NotificationCenter.default.addObserver(
                forName: .libraryLocationsDidChange,
                object: nil,
                queue: .main
            ) { _ in
                Task { @MainActor in
                    SiriLibraryStore.shared.scheduleReindex()
                }
            }
        }
        #endif
        #if DEBUG && !ATELIER_SCREENSHOTS
        ScreenshotStage.prepare()
        #endif
    }

    #if DEBUG && ATELIER_SCREENSHOTS
    func application(_ application: NSApplication, open urls: [URL]) {
        let defaults = UserDefaults.standard
        guard urls.count == 1, let library = urls.first, library.isFileURL,
              let run = defaults.string(forKey: "AtelierCaptureRoot").flatMap(UUID.init(uuidString:)),
              let language = defaults.string(forKey: "ScreenshotLanguage"), ["en", "ja"].contains(language),
              library.standardizedFileURL == URL.downloadsDirectory.appending(path: run.uuidString)
                .appending(path: language).appending(path: "Documents", directoryHint: .isDirectory).standardizedFileURL
        else { return }
        _ = library.startAccessingSecurityScopedResource()
    }
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG && ATELIER_SCREENSHOTS
        ScreenshotStage.prepare()
        #endif
        videoWindowController = VideoWindowController()
        showMainWindow(nil)
        #if !(DEBUG && ATELIER_SCREENSHOTS)
        MCPServerManager.shared.toolHandler.onLibraryChange = { [weak self] paths in
            self?.mainWindowController?.splitViewController.libraryDidChange(atPaths: paths)
        }
        MCPServerManager.shared.toolHandler.hasUnsavedEdits = { [weak self] url in
            guard let self else { return false }
            return mainWindowController?.splitViewController.inspectorModel.hasUnsavedEdits(at: url) == true
                || subtitleEditorWindows.values.contains { $0.hasUnsavedEdits(at: url) }
        }
        MCPServerManager.shared.startIfEnabled()
        #endif
        #if DEBUG
        if ScreenshotStage.isRequested, let mainWindowController {
            ScreenshotStage.stage(mainWindowController)
        }
        #endif
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow(nil)
        }
        return true
    }

    /// Music keeps playing with the window closed, as it does in Music.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        FileLock.close()
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        true
    }

    // MARK: - Windows

    @objc func showMainWindow(_ sender: Any?) {
        if mainWindowController == nil {
            mainWindowController = MainWindowController()
        }
        mainWindowController?.showWindow(nil)
        mainWindowController?.window?.makeKeyAndOrderFront(nil)
    }

    @objc func showAbout(_ sender: Any?) {
        NSApp.orderFrontStandardAboutPanel(options: [.credits: AboutCredits.make()])
    }

    @objc func showSettings(_ sender: Any?) {
        SettingsWindowController.shared.showWindow(sender)
    }

    @objc func openGitHub(_ sender: Any?) {
        NSWorkspace.shared.open(Self.sourceCodeURL)
    }

    /// Adds folders to the sidebar, so Melodee can play music kept anywhere on the Mac.
    @objc func addFolder(_ sender: Any?) {
        showMainWindow(nil)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = MacText.string("AddFolder.Prompt")
        panel.message = MacText.string("AddFolder.Message")
        let handler: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK else { return }
            let bookmarks = panel.urls.compactMap { MacServices.shared.externalFolders.addBookmark(for: $0) }
            NotificationCenter.default.post(name: .libraryLocationsDidChange, object: nil)
            if let bookmark = bookmarks.last {
                self?.mainWindowController?.splitViewController.sidebarViewController.select(.folder(bookmark))
            }
        }
        if let window = mainWindowController?.window {
            panel.beginSheetModal(for: window, completionHandler: handler)
        } else {
            panel.begin(completionHandler: handler)
        }
    }

    // MARK: - Playback

    @objc func togglePlayPause(_ sender: Any?) {
        player.togglePlayPause()
    }

    @objc func nextTrack(_ sender: Any?) {
        player.skipToNextTrack()
    }

    @objc func previousTrack(_ sender: Any?) {
        player.backToPreviousTrack()
    }

    @objc func setRepeatMode(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String, let mode = RepeatMode(rawValue: rawValue) else {
            return
        }
        player.repeatMode = mode
    }

    @objc func setSkipButtonMode(_ sender: NSMenuItem) {
        guard let rawValue = sender.representedObject as? String, let mode = SkipButtonMode(rawValue: rawValue) else {
            return
        }
        player.skipButtonMode = mode
    }

    @objc func toggleLevelVolume(_ sender: NSMenuItem) {
        player.levelVolume.isOn.toggle()
    }

    @objc func clearQueue(_ sender: Any?) {
        player.clearQueue()
    }

    // MARK: - Subtitles & Lyrics

    @objc func selectSubtitleTrack(_ sender: NSMenuItem) {
        let trackID = sender.representedObject as? String
        player.subtitleController.selectTrack(trackID)
    }

    @objc func editCurrentVideoSubtitles(_ sender: Any?) {
        guard let file = player.currentFile, file.type == .video else { return }
        openSubtitleEditor(for: file)
    }

    func openSubtitleEditor(for file: FSFile) {
        let key = FilesystemManager.normalizedPath(file.path)
        if let existing = subtitleEditorWindows[key] {
            existing.showWindow(nil)
            existing.window?.makeKeyAndOrderFront(nil)
            return
        }
        let controller = SubtitleEditorWindowController(
            file: file,
            onSaved: { [weak self] _ in
                self?.mainWindowController?.browser.reload()
            },
            onClose: { [weak self] closedKey in
                self?.subtitleEditorWindows.removeValue(forKey: closedKey)
            }
        )
        subtitleEditorWindows[key] = controller
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }
}

extension AppDelegate: NSMenuDelegate {

    func menuNeedsUpdate(_ menu: NSMenu) {
        SubtitleMenuBuilder.populate(menu, player: player, target: self)
    }
}

extension AppDelegate: NSMenuItemValidation {

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(showLyrics(_:)), #selector(showVisualizer(_:)):
            return player.currentFile?.type == .audio
        case #selector(togglePlayPause(_:)):
            menuItem.title = MacText.string(player.isPlaying ? "NowPlaying.Pause" : "NowPlaying.Play")
            // Space types a space while editing text, so leave it to the text field
            if NSApp.keyWindow?.firstResponder is NSText {
                return false
            }
            return player.canPlay
        case #selector(nextTrack(_:)):
            // Leaves Command-Left and Command-Right to text being edited
            return player.canGoToNextTrack && !(NSApp.keyWindow?.firstResponder is NSText)
        case #selector(previousTrack(_:)):
            return player.canGoToPreviousTrack && !(NSApp.keyWindow?.firstResponder is NSText)
        case #selector(setRepeatMode(_:)):
            menuItem.state = (menuItem.representedObject as? String) == player.repeatMode.rawValue ? .on : .off
        case #selector(setSkipButtonMode(_:)):
            menuItem.state = (menuItem.representedObject as? String) == player.skipButtonMode.rawValue ? .on : .off
        case #selector(toggleLevelVolume(_:)):
            menuItem.state = player.levelVolume.isOn ? .on : .off
        case #selector(clearQueue(_:)):
            return player.canPlay
        case #selector(editCurrentVideoSubtitles(_:)):
            return player.isPlayingVideo
        default:
            break
        }
        return true
    }
}
