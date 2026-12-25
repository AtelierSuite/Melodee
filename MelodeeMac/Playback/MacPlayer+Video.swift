//
//  MacPlayer+Video.swift
//  Melodee
//

import Foundation

extension MacPlayer {

    /// Keeps the play state in sync when the video is controlled from its own window,
    /// and moves on once a video finishes. VLCKit's events arrive on the main queue.
    func setUpVideoPlayer() {
        subtitleController.onChange = { [weak self] in
            self?.notifyChange()
        }
        levelVolume.onGainChanged = { [weak self] gain in
            self?.extendedVideoPlayer.levelGain = gain
        }
        extendedVideoPlayer.onFinished = { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isPlayingVideo else { return }
                self.handleRenderingComplete()
            }
        }
        extendedVideoPlayer.onFailed = { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isPlayingVideo else { return }
                debugPrint("VLCKit failed to play video.")
                self.handlePlaybackFailure()
            }
        }
        extendedVideoPlayer.onPausedChanged = { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isPlayingVideo else { return }
                self.notifyChange()
            }
        }
        extendedVideoPlayer.onVideoSizeChanged = { [weak self] size in
            MainActor.assumeIsolated {
                guard let self, self.isPlayingVideo, size != self.videoSize else { return }
                self.videoSize = size
                self.notifyChange()
            }
        }
        extendedVideoPlayer.onTextTracksChanged = { [weak self] tracks in
            MainActor.assumeIsolated {
                guard let self, self.isPlayingVideo else { return }
                self.subtitleController.updateExtendedTextTracks(tracks)
            }
        }
    }

    func stopVideo() {
        extendedVideoPlayer.stop()
        videoSize = nil
    }

    func startSubtitleTimer() {
        stopSubtitleTimer()
        subtitleTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isPlayingVideo, let time = self.playbackTime else { return }
                self.subtitleController.update(currentTime: time.currentTime)
            }
        }
    }

    func stopSubtitleTimer() {
        subtitleTimer?.invalidate()
        subtitleTimer = nil
    }

    /// Refreshes subtitles or reloads the playing video after edits in the subtitle & lyrics editor.
    func subtitlesDidChange(forPath path: String, videoFileChangedOnDisk: Bool) {
        guard let currentFile,
              FilesystemManager.normalizedPath(currentFile.path) == FilesystemManager.normalizedPath(path) else {
            return
        }
        if videoFileChangedOnDisk, let currentIndex {
            let resumeTime = playbackTime?.currentTime
            let wasPlaying = isPlaying
            play(at: currentIndex)
            if let resumeTime, resumeTime > 0 {
                seek(to: resumeTime)
            }
            if !wasPlaying {
                pause()
            }
        } else {
            subtitleController.reloadAfterEdit()
        }
    }
}
