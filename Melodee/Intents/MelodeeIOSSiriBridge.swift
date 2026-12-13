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
        SiriLibraryStore.shared.onReindexPlatformEntities = { [weak self] in
            await self?.reindexAllPlaylists()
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
        guard PlaylistManager.isPlaylistFile(url),
              let playlist = PlaylistManager.load(from: url) else { return nil }
        let path = url.path(percentEncoded: false)
        let folderName = SiriLibraryStore.shared.folderDisplayName(for: url.deletingLastPathComponent())
        return PlaylistEntity(
            id: SiriLibraryStore.shared.stableID(forPath: path),
            name: playlist.name,
            folderName: folderName,
            trackCount: playlist.files.count
        )
    }

    func allPlaylistEntities() -> [PlaylistEntity] {
        let fileManager = AppServices.shared.fileManager
        var seen = Set<String>()
        var results: [PlaylistEntity] = []

        func walk(_ directoryURL: URL) {
            for object in fileManager.files(in: directoryURL, recursive: false) {
                if let dir = object as? FSDirectory {
                    walk(URL(filePath: dir.path))
                } else if let file = object as? FSFile, PlaylistManager.isPlaylistFile(file) {
                    let id = SiriLibraryStore.shared.stableID(forPath: file.path)
                    guard seen.insert(id).inserted,
                          let entity = playlistEntity(forURL: URL(filePath: file.path)) else { continue }
                    results.append(entity)
                }
            }
        }

        for root in SiriLibraryStore.shared.libraryRoots() {
            walk(root.url)
        }
        return results
    }

    func reindexAllPlaylists() async {
        let playlists = allPlaylistEntities()
        try? await CSSearchableIndex.default().indexAppEntities(playlists)
    }

    func reindexPlaylist(at url: URL) async {
        guard let entity = playlistEntity(forURL: url) else { return }
        try? await CSSearchableIndex.default().indexAppEntities([entity])
    }
}
