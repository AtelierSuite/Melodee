import AppIntents

enum PlaybackActivityAction: Sendable {
    case togglePlayPause
    case back
    case forward
}

/// Carries the Live Activity's button taps to the player. Only the app sets it, as the intents run in the app.
@MainActor
enum PlaybackActivityControls {
    static var perform: ((PlaybackActivityAction) -> Void)?
}

struct TogglePlaybackIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "PlaybackActivity.PlayPause"
    static let isDiscoverable: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        PlaybackActivityControls.perform?(.togglePlayPause)
        return .result()
    }
}

struct PlaybackBackIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "PlaybackActivity.Back"
    static let isDiscoverable: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        PlaybackActivityControls.perform?(.back)
        return .result()
    }
}

struct PlaybackForwardIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "PlaybackActivity.Forward"
    static let isDiscoverable: Bool = false

    @MainActor
    func perform() async throws -> some IntentResult {
        PlaybackActivityControls.perform?(.forward)
        return .result()
    }
}
