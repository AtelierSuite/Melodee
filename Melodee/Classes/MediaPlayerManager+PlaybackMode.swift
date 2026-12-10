import UIKit

extension MediaPlayerManager {

    /// Plays every engine at the mix volume in mixed mode, and at full volume otherwise.
    func applyOutputVolume() {
        let volume = playbackMode == .mixed ? mixVolume : 1.0
        audioPlayer.mainMixerNode.outputVolume = volume
        videoPlayer.volume = volume
        extendedVideoPlayer.volume = volume
    }

    @MainActor
    func updatePlaybackActivity(albumArt: UIImage) {
        guard showsLiveActivityControls, isPlaybackActive else {
            playbackActivity.update(nil)
            return
        }
        let skipsByInterval = skipsByInterval()
        let canSeek = supportsSeeking()
        let state = PlaybackActivityAttributes.ContentState(
            title: currentlyPlayingTitle() ?? String(localized: "Shared.NoFilePlaying"),
            subtitle: currentlyPlayingArtistName() ?? currentlyPlayingAlbumName() ?? "",
            artwork: nil,
            isPaused: !isEnginePlaying(),
            skipsByInterval: skipsByInterval,
            canGoBack: skipsByInterval ? canSeek : (canGoToPreviousTrack() || canSeek),
            canGoForward: skipsByInterval ? canSeek : canGoToNextTrack()
        )
        playbackActivity.update(state, artwork: albumArt,
                                artworkID: "\(currentlyPlayingID)-\(metadataRefreshTrigger)")
    }

    func performPlaybackActivityAction(_ action: PlaybackActivityAction) {
        switch action {
        case .togglePlayPause:
            if isEnginePlaying() {
                pause()
            } else if canStartPlayback() {
                play()
            }
        case .back:
            if skipsByInterval() {
                skipBackward()
            } else if canGoToPreviousTrack() {
                backToPreviousTrack()
            } else {
                seekTo(0.0)
            }
        case .forward:
            if skipsByInterval() {
                skipForward()
            } else {
                skipToNextTrack()
            }
        }
    }
}
