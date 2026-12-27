import Foundation

/// Owns the managers shared by every scene, so they exist and are set up even when
/// the app is launched without the phone UI (e.g. from CarPlay).
@MainActor
final class AppServices {

    static let shared = AppServices()

    let fileManager = FilesystemManager()
    let mediaPlayerManager = MediaPlayerManager()
    let fileDownloadManager = FileDownloadManager()
    let externalFoldersManager = ExternalFoldersManager()
    private(set) var playbackSuggestions: PlaybackSuggestions?

    private var hasStarted: Bool = false

    private init() { }

    /// Prepares the managers and restores the previous session. Safe to call more than once.
    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        #if DEBUG && ATELIER_SCREENSHOTS && targetEnvironment(simulator)
        guard let root = fileManager.documentsDirectoryURL else { return }
        let defaults = UserDefaults.standard
        guard let folder = defaults.string(forKey: "ScreenshotQueue"),
              !folder.contains(".."), !folder.hasPrefix("/") else { return }
        let album = root.appending(path: folder, directoryHint: .isDirectory)
        let tracks = FilesystemManager.playableFiles(for: [album], types: [.audio])
            .sorted { $0.name < $1.name }
        mediaPlayerManager.stageQueue(tracks, index: defaults.integer(forKey: "ScreenshotTrack"),
                                     duration: defaults.double(forKey: "ScreenshotDuration"))
        #else
        debugPrint("Creating placeholder files")
        fileManager.createPlaceholders()
        mediaPlayerManager.downloadManager = fileDownloadManager
        mediaPlayerManager.stateStore = PlaybackStateStore(
            documentsDirectoryURL: fileManager.documentsDirectoryURL,
            cloudDocumentsDirectoryURL: fileManager.cloudDocumentsDirectoryURL,
            externalFolders: externalFoldersManager
        )
        mediaPlayerManager.restorePlaybackState()
        let playbackSuggestions = PlaybackSuggestions(mediaPlayer: mediaPlayerManager)
        self.playbackSuggestions = playbackSuggestions
        playbackSuggestions.update()
        if #available(iOS 27.3, visionOS 27.3, *) {
            MelodeeIOSSiriBridge.shared.register()
            SiriLibraryStore.shared.scheduleReindex()
        }
        #endif
    }
}
