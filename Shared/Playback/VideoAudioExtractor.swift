import Foundation
import VLCKit

/// Decodes a video's audio into a FLAC file with VLC, faster than real time, so its loudness can be measured.
@MainActor
final class VideoAudioExtractor: NSObject {

    private let player = VLCMediaPlayer(library: ExtendedVideoPlayer.library)
    private var continuation: CheckedContinuation<Bool, Never>?

    /// Whether the whole of the video's audio was written to `destination`. Cancelling the task stops early.
    static func extract(from url: URL, to destination: URL) async -> Bool {
        let extractor = VideoAudioExtractor()
        return await withTaskCancellationHandler {
            await extractor.run(from: url, to: destination)
        } onCancel: {
            Task { @MainActor in extractor.finish(false) }
        }
    }

    private func run(from url: URL, to destination: URL) async -> Bool {
        guard !Task.isCancelled, let media = VLCMedia(url: url) else { return false }
        let path = destination.path(percentEncoded: false)
        media.addOption(":sout=#transcode{acodec=flac}:std{access=file,mux=raw,dst=\"\(path)\"}")
        media.addOption(":no-sout-video")
        media.addOption(":no-sout-spu")
        player.delegate = self
        player.media = media
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            player.play()
        }
    }

    private func finish(_ succeeded: Bool) {
        guard let continuation else { return }
        self.continuation = nil
        player.delegate = nil
        player.stop()
        continuation.resume(returning: succeeded)
    }
}

extension VideoAudioExtractor: VLCMediaPlayerDelegate {

    nonisolated func mediaPlayerStateChanged(_ newState: VLCMediaPlayerState) {
        guard newState == .stopped || newState == .error else { return }
        Task { @MainActor in
            self.finish(newState == .stopped)
        }
    }
}
