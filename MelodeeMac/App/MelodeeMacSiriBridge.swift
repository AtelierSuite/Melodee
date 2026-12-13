import Foundation

@available(macOS 27.3, *)
@MainActor
final class MelodeeMacSiriBridge: SiriPlaybackControlling {

    static let shared = MelodeeMacSiriBridge()

    private init() {}

    func register() {
        SiriPlaybackBridge.shared.controller = self
        SiriLibraryStore.shared.configure(
            fileManager: MacServices.shared.fileManager,
            externalFolders: MacServices.shared.externalFolders
        )
    }

    func ensureStarted() {
        if SiriLibraryStore.shared.fileManager == nil {
            register()
        }
    }

    func playFile(_ file: FSFile) throws {
        MacServices.shared.player.play([file], startingAt: 0)
    }

    func playFiles(_ files: [FSFile], shuffle: Bool) throws {
        let ordered = shuffle ? files.shuffled() : files
        guard !ordered.isEmpty else { throw MelodeeSiriError.queueEmpty }
        MacServices.shared.player.play(ordered, startingAt: 0)
    }

    func queueFile(_ file: FSFile, position: QueuePositionOption) throws {
        let player = MacServices.shared.player
        switch position {
        case .next:
            player.playNext([file])
        case .last:
            player.playLast([file])
        }
    }

    func performControl(_ action: PlaybackControlAction) throws {
        let player = MacServices.shared.player
        switch action {
        case .play:
            guard player.canPlay else { throw MelodeeSiriError.nothingPlaying }
            player.resume()
        case .pause:
            guard player.currentFile != nil else { throw MelodeeSiriError.nothingPlaying }
            player.pause()
        case .togglePlayPause:
            guard player.canPlay else { throw MelodeeSiriError.nothingPlaying }
            player.togglePlayPause()
        case .stop:
            player.stop()
        case .nextTrack:
            guard player.canGoToNextTrack else { throw MelodeeSiriError.nothingPlaying }
            player.skipToNextTrack()
        case .previousTrack:
            guard player.canGoToPreviousTrack else { throw MelodeeSiriError.nothingPlaying }
            player.backToPreviousTrack()
        case .skipForward:
            guard player.currentFile != nil else { throw MelodeeSiriError.nothingPlaying }
            player.skipForward()
        case .skipBackward:
            guard player.currentFile != nil else { throw MelodeeSiriError.nothingPlaying }
            player.skipBackward()
        }
    }

    func seek(toSeconds: Double?, byOffsetSeconds: Double?) throws {
        let player = MacServices.shared.player
        guard player.currentFile != nil else { throw MelodeeSiriError.nothingPlaying }
        guard player.supportsSeeking else { throw MelodeeSiriError.seekingUnsupported }
        if let toSeconds {
            player.seek(to: max(0, toSeconds))
        } else if let byOffsetSeconds, let current = player.playbackTime?.currentTime {
            player.seek(to: max(0, current + byOffsetSeconds))
        } else {
            throw MelodeeSiriError.seekingUnsupported
        }
    }

    func setRepeatMode(_ mode: RepeatMode) {
        MacServices.shared.player.repeatMode = mode
    }

    func setLevelVolume(enabled: Bool) {
        MacServices.shared.player.levelVolume.isOn = enabled
    }

    func nowPlayingSnapshot() -> NowPlayingSnapshot {
        let player = MacServices.shared.player
        let time = player.playbackTime
        return NowPlayingSnapshot(
            title: player.metadata?.title ?? player.currentFile?.name ?? "",
            artist: player.metadata?.artist,
            album: player.metadata?.album,
            isPlaying: player.isPlaying,
            elapsedSeconds: time.map { Int($0.currentTime.rounded()) },
            durationSeconds: time.map { Int($0.totalTime.rounded()) },
            queueCount: player.queue.count,
            repeatMode: RepeatModeOption(repeatMode: player.repeatMode),
            levelVolumeEnabled: player.levelVolume.isOn
        )
    }

    func notifyFileChangedOnDisk(atPath path: String) {
        MacServices.shared.player.fileDidChangeOnDisk(atPath: path)
    }
}
