import Foundation

/// Platform bridge so shared Siri ToolIntents control MediaPlayerManager on iOS/iPadOS and MacPlayer on macOS.
@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@MainActor
protocol SiriPlaybackControlling: AnyObject, Sendable {
    func ensureStarted()
    func playFile(_ file: FSFile) throws
    func playFiles(_ files: [FSFile], shuffle: Bool) throws
    func queueFile(_ file: FSFile, position: QueuePositionOption) throws
    func performControl(_ action: PlaybackControlAction) throws
    func seek(toSeconds: Double?, byOffsetSeconds: Double?) throws
    func setRepeatMode(_ mode: RepeatMode)
    func setLevelVolume(enabled: Bool)
    func nowPlayingSnapshot() -> NowPlayingSnapshot
    func notifyFileChangedOnDisk(atPath path: String)
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@MainActor
final class SiriPlaybackBridge: Sendable {
    static let shared = SiriPlaybackBridge()
    var controller: (any SiriPlaybackControlling)?
    private init() {}
}
