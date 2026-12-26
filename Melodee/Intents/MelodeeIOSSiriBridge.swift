import CoreSpotlight
import Foundation

@available(iOS 27.3, visionOS 27.3, *)
@MainActor
final class MelodeeIOSSiriBridge: SiriPlaybackControlling {

    static let shared = MelodeeIOSSiriBridge()

    private init() {}

    func register() {
        SiriPlaybackBridge.shared.controller = self
        SiriLibraryStore.shared.configure(
            fileManager: AppServices.shared.fileManager,
            externalFolders: AppServices.shared.externalFoldersManager
        )
        SiriLibraryStore.shared.onReindexPlatformEntities = { roots in
            await Self.reindexAllPlaylists(roots: roots)
        }
    }

    func ensureStarted() {
        AppServices.shared.start()
        if SiriLibraryStore.shared.fileManager == nil {
            register()
        }
    }

    func playFile(_ file: FSFile) throws {
        AppServices.shared.mediaPlayerManager.playImmediately(file)
    }

    func playFiles(_ files: [FSFile], shuffle: Bool) throws {
        let ordered = shuffle ? files.shuffled() : files
        guard !ordered.isEmpty else { throw MelodeeSiriError.queueEmpty }
        AppServices.shared.mediaPlayerManager.playQueue(ordered, startingAt: 0)
    }

    func queueFile(_ file: FSFile, position: QueuePositionOption) throws {
        let player = AppServices.shared.mediaPlayerManager
        switch position {
        case .next:
            player.queueNext(file: file)
        case .last:
            player.queueLast(file: file)
        }
    }

    func performControl(_ action: PlaybackControlAction) throws {
        let player = AppServices.shared.mediaPlayerManager
        switch action {
        case .play:
            guard player.canStartPlayback() else { throw MelodeeSiriError.nothingPlaying }
            player.play()
        case .pause:
            guard player.isPlaybackActive else { throw MelodeeSiriError.nothingPlaying }
            player.pause()
        case .togglePlayPause:
            if player.isPlaybackActive && !player.isPaused {
                player.pause()
            } else if player.canStartPlayback() {
                player.play()
            } else {
                throw MelodeeSiriError.nothingPlaying
            }
        case .stop:
            player.stop()
        case .nextTrack:
            guard player.canGoToNextTrack() else { throw MelodeeSiriError.nothingPlaying }
            player.skipToNextTrack()
        case .previousTrack:
            guard player.canGoToPreviousTrack() else { throw MelodeeSiriError.nothingPlaying }
            player.backToPreviousTrack()
        case .skipForward:
            guard player.isPlaybackActive else { throw MelodeeSiriError.nothingPlaying }
            player.skipForward()
        case .skipBackward:
            guard player.isPlaybackActive else { throw MelodeeSiriError.nothingPlaying }
            player.skipBackward()
        }
    }

    func seek(toSeconds: Double?, byOffsetSeconds: Double?) throws {
        let player = AppServices.shared.mediaPlayerManager
        guard player.isPlaybackActive else { throw MelodeeSiriError.nothingPlaying }
        guard player.supportsSeeking() else { throw MelodeeSiriError.seekingUnsupported }
        if let toSeconds {
            player.seekTo(max(0, toSeconds))
        } else if let byOffsetSeconds {
            player.skip(by: byOffsetSeconds)
        } else {
            throw MelodeeSiriError.seekingUnsupported
        }
    }

    func setRepeatMode(_ mode: RepeatMode) {
        AppServices.shared.mediaPlayerManager.repeatMode = mode
    }

    func setLevelVolume(enabled: Bool) {
        AppServices.shared.mediaPlayerManager.levelVolume.isOn = enabled
    }

    func nowPlayingSnapshot() -> NowPlayingSnapshot {
        let player = AppServices.shared.mediaPlayerManager
        let time = player.playbackTime()
        return NowPlayingSnapshot(
            title: player.currentlyPlayingTitle() ?? "",
            artist: player.currentlyPlayingArtistName(),
            album: player.currentlyPlayingAlbumName(),
            isPlaying: player.isPlaybackActive && !player.isPaused,
            elapsedSeconds: time.map { Int($0.currentTime.rounded()) },
            durationSeconds: time.map { Int($0.totalTime.rounded()) },
            queueCount: player.queue.count,
            repeatMode: RepeatModeOption(repeatMode: player.repeatMode),
            levelVolumeEnabled: player.levelVolume.isOn
        )
    }

    func notifyFileChangedOnDisk(atPath path: String) {
        AppServices.shared.mediaPlayerManager.fileDidChangeOnDisk(atPath: path)
    }

    // MARK: - Playlists

    func playlistEntity(forURL url: URL) -> PlaylistEntity? {
        Self.playlistEntity(forURL: url, roots: SiriLibraryStore.shared.libraryRoots())
    }

    nonisolated static func playlistEntity(forURL url: URL, roots: [SiriLibraryStore.LibraryRoot]) -> PlaylistEntity? {
        guard PlaylistManager.isPlaylistFile(url),
              let playlist = PlaylistManager.load(from: url) else { return nil }
        let path = url.path(percentEncoded: false)
        let folderName = SiriLibraryStore.folderDisplayName(for: url.deletingLastPathComponent(), roots: roots)
        return PlaylistEntity(
            id: SiriLibraryStore.stableID(forPath: path, roots: roots),
            name: playlist.name,
            folderName: folderName,
            trackCount: playlist.files.count
        )
    }

    nonisolated static func allPlaylistEntities(roots: [SiriLibraryStore.LibraryRoot]) -> [PlaylistEntity] {
        let fileManager = FileManager.default
        var seen = Set<String>()
        var results: [PlaylistEntity] = []

        func walk(_ directoryURL: URL, isRoot: Bool) {
            guard !Task.isCancelled else { return }
            guard let contents = try? fileManager.contentsOfDirectory(
                at: directoryURL,
                includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
                options: []
            ) else { return }
            for url in contents {
                guard !Task.isCancelled else { return }
                if (isRoot && url.hasDirectoryPath && url.lastPathComponent == ".Trash") || TrimBackups.isBackup(url) {
                    continue
                }
                if url.hasDirectoryPath {
                    walk(url, isRoot: false)
                } else {
                    let resolvedURL = FilesystemManager.fileURL(for: url)
                    guard PlaylistManager.isPlaylistFile(resolvedURL) else { continue }
                    let id = SiriLibraryStore.stableID(forPath: resolvedURL.path(percentEncoded: false), roots: roots)
                    guard seen.insert(id).inserted,
                          let entity = playlistEntity(forURL: resolvedURL, roots: roots) else { continue }
                    results.append(entity)
                }
            }
        }

        for root in roots where !Task.isCancelled {
            walk(root.url, isRoot: true)
        }
        return results
    }

    nonisolated static func reindexAllPlaylists(roots: [SiriLibraryStore.LibraryRoot]) async {
        let playlists = allPlaylistEntities(roots: roots)
        guard !Task.isCancelled else { return }
        let index = CSSearchableIndex.default()
        try? await index.deleteAppEntities(ofType: PlaylistEntity.self)
        try? await index.indexAppEntities(playlists)
    }

    func reindexPlaylist(at url: URL) async {
        let roots = SiriLibraryStore.shared.libraryRoots()
        let entity = await Task.detached(priority: .utility) {
            Self.playlistEntity(forURL: url, roots: roots)
        }.value
        guard let entity else { return }
        try? await CSSearchableIndex.default().indexAppEntities([entity])
    }
}
