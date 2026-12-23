import Foundation

/// Which player plays video files.
enum VideoEngine {
    /// Apple's AVPlayer.
    case standard
    /// VLCKit, which plays more formats and deinterlaces interlaced video.
    case extended

    static let current: VideoEngine = .extended
}
