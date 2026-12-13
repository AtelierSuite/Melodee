import AppIntents
import Foundation

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
enum MediaKindOption: String, AppEnum {
    case audio
    case video

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Media Type"

    static let caseDisplayRepresentations: [MediaKindOption: DisplayRepresentation] = [
        .audio: DisplayRepresentation(title: "Audio", subtitle: "Music, podcasts, or other audio files"),
        .video: DisplayRepresentation(title: "Video", subtitle: "Video files with audio playback")
    ]
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
enum RepeatModeOption: String, AppEnum {
    case none
    case single
    case all

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Repeat Mode"

    static let caseDisplayRepresentations: [RepeatModeOption: DisplayRepresentation] = [
        .none: DisplayRepresentation(title: "Off", subtitle: "Stop after the queue finishes"),
        .single: DisplayRepresentation(title: "Repeat One", subtitle: "Repeat the current track continuously"),
        .all: DisplayRepresentation(title: "Repeat All", subtitle: "Repeat the entire playback queue")
    ]

    var repeatMode: RepeatMode {
        switch self {
        case .none: .none
        case .single: .single
        case .all: .all
        }
    }

    init(repeatMode: RepeatMode) {
        switch repeatMode {
        case .none: self = .none
        case .single: self = .single
        case .all: self = .all
        }
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
enum QueuePositionOption: String, AppEnum {
    case next
    case last

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Queue Position"

    static let caseDisplayRepresentations: [QueuePositionOption: DisplayRepresentation] = [
        .next: DisplayRepresentation(title: "Play Next", subtitle: "Insert immediately after the current track"),
        .last: DisplayRepresentation(title: "Play Last", subtitle: "Append to the end of the queue")
    ]
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
enum PlaybackControlAction: String, AppEnum {
    case play
    case pause
    case togglePlayPause
    case stop
    case nextTrack
    case previousTrack
    case skipForward
    case skipBackward

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Playback Action"

    static let caseDisplayRepresentations: [PlaybackControlAction: DisplayRepresentation] = [
        .play: DisplayRepresentation(title: "Play", subtitle: "Resume or start playback"),
        .pause: DisplayRepresentation(title: "Pause", subtitle: "Pause playback at the current position"),
        .togglePlayPause: DisplayRepresentation(title: "Toggle Play/Pause", subtitle: "Play if paused, or pause if playing"),
        .stop: DisplayRepresentation(title: "Stop", subtitle: "Stop playback and reset the player"),
        .nextTrack: DisplayRepresentation(title: "Next Track", subtitle: "Skip to the next track in the queue"),
        .previousTrack: DisplayRepresentation(title: "Previous Track", subtitle: "Go back to the previous track or restart the current track"),
        .skipForward: DisplayRepresentation(title: "Skip Forward", subtitle: "Jump forward by the configured skip interval"),
        .skipBackward: DisplayRepresentation(title: "Skip Backward", subtitle: "Jump backward by the configured skip interval")
    ]
}

enum MelodeeSiriError: Error, CustomLocalizedStringResourceConvertible {
    case fileNotFound(String)
    case fileEvicted(String)
    case folderNotFound(String)
    case folderEmpty(String)
    case playlistNotFound(String)
    case playlistEmpty(String)
    case nothingPlaying
    case queueEmpty
    case seekingUnsupported
    case fileNotTaggable(String)
    case tagUpdateEmpty
    case tagSaveFailed(String)
    case playlistSaveFailed(String)
    case invalidVolume

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .fileNotFound(let name):
            "Could not find \"\(name)\" in Melodee's library. Make sure the file is still in a connected folder."
        case .fileEvicted(let name):
            "\"\(name)\" is stored in iCloud and not downloaded yet. Open Melodee to download it before playing."
        case .folderNotFound(let name):
            "Could not find the folder \"\(name)\" in Melodee's library."
        case .folderEmpty(let name):
            "The folder \"\(name)\" does not contain any playable audio or video files."
        case .playlistNotFound(let name):
            "Could not find the playlist \"\(name)\" in Melodee."
        case .playlistEmpty(let name):
            "The playlist \"\(name)\" does not contain any playable tracks."
        case .nothingPlaying:
            "Nothing is currently loaded or playing in Melodee. Play a track, folder, or playlist first."
        case .queueEmpty:
            "Melodee's playback queue is empty."
        case .seekingUnsupported:
            "Seeking is not supported for the currently playing file."
        case .fileNotTaggable(let name):
            "\"\(name)\" is not an audio format that supports embedded tag editing."
        case .tagUpdateEmpty:
            "No tag fields were provided to update. Specify at least one field such as title, artist, album, or genre."
        case .tagSaveFailed(let name):
            "Failed to save updated tags to \"\(name)\". Check that the file is downloaded and writable."
        case .playlistSaveFailed(let name):
            "Could not save the playlist \"\(name)\"."
        case .invalidVolume:
            "Mix volume must be between 0 and 100 percent."
        }
    }
}
