import ActivityKit
import Foundation

/// The Live Activity with playback controls, shown while playing in mixed mode.
struct PlaybackActivityAttributes: ActivityAttributes {

    struct ContentState: Codable, Hashable {
        var title: String
        var subtitle: String
        /// A small JPEG thumbnail of the artwork.
        var artwork: Data?
        var isPaused: Bool
        /// Whether the back and forward buttons skip within the file instead of changing tracks.
        var skipsByInterval: Bool
        var canGoBack: Bool
        var canGoForward: Bool
    }
}
