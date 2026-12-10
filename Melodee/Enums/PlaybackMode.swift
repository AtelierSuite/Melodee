import Foundation

/// Whether Melodee takes over audio, or plays alongside audio from other apps.
enum PlaybackMode: String, CaseIterable, Identifiable {
    /// Stops other apps' audio, and shows in the system's Now Playing controls.
    case exclusive
    /// Plays alongside other apps' audio, at its own volume, with controls in a Live Activity.
    case mixed

    static let storageKey = "PlaybackMode"
    private static let legacyMixStorageKey = "MixWithOtherAudio"

    var id: String { rawValue }

    static var current: PlaybackMode {
        get {
            if let mode = UserDefaults.standard.string(forKey: storageKey).flatMap(PlaybackMode.init(rawValue:)) {
                return mode
            }
            return UserDefaults.standard.bool(forKey: legacyMixStorageKey) ? .mixed : .exclusive
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: storageKey)
            UserDefaults.standard.removeObject(forKey: legacyMixStorageKey)
        }
    }

    /// How loud Melodee plays in mixed mode, from 0 to 1.
    static var mixVolume: Float {
        get {
            UserDefaults.standard.object(forKey: mixVolumeStorageKey) as? Float ?? 1.0
        }
        set {
            UserDefaults.standard.set(newValue, forKey: mixVolumeStorageKey)
        }
    }
    private static let mixVolumeStorageKey = "PlaybackMode.MixVolume"

    /// Whether mixed mode shows playback controls in a Live Activity instead of the system's Now Playing controls.
    static var usesLiveActivityControls: Bool {
        get {
            UserDefaults.standard.bool(forKey: liveActivityControlsStorageKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: liveActivityControlsStorageKey)
        }
    }
    private static let liveActivityControlsStorageKey = "PlaybackMode.UsesLiveActivityControls"
}
