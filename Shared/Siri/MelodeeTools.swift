import AppIntents
import Foundation
import Prelude
import SFBAudioEngine

// MARK: - Playback & Queue Tools (iOS, iPadOS, macOS)

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct PlayMelodeeTrackIntent {
    static let title: LocalizedStringResource = "Play Media File in Melodee"
    static let description = IntentDescription(
        "Starts playing a specific local, iCloud, or external audio or video file from Melodee's file library.",
        categoryName: "Playback",
        searchKeywords: ["play", "track", "song", "audio", "video", "file", "listen"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Media File", description: "The audio or video file from Melodee's library to play")
    var file: MediaFileEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Play \(\.$file) in Melodee")
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<NowPlayingSnapshot> {
        guard let controller = SiriPlaybackBridge.shared.controller else {
            throw MelodeeSiriError.nothingPlaying
        }
        controller.ensureStarted()
        guard let fsFile = SiriLibraryStore.shared.fsFile(forStableID: file.id) else {
            throw MelodeeSiriError.fileNotFound(file.title)
        }
        if fsFile.isEvicted() {
            throw MelodeeSiriError.fileEvicted(file.title)
        }
        try controller.playFile(fsFile)
        return .result(value: controller.nowPlayingSnapshot())
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct PlayMelodeeFolderIntent {
    static let title: LocalizedStringResource = "Play Folder in Melodee"
    static let description = IntentDescription(
        "Plays all playable audio and video files inside a folder from Melodee's library, optionally shuffled.",
        categoryName: "Playback",
        searchKeywords: ["folder", "album", "directory", "shuffle", "play folder"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Folder", description: "The library folder in Melodee whose media files should be played")
    var folder: LibraryFolderEntity

    @Parameter(title: "Shuffle", description: "Whether to shuffle the folder's tracks before starting playback", default: false)
    var shuffle: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Play \(\.$folder) in Melodee") {
            \.$shuffle
        }
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<NowPlayingSnapshot> {
        guard let controller = SiriPlaybackBridge.shared.controller,
              let fileManager = SiriLibraryStore.shared.fileManager else {
            throw MelodeeSiriError.folderNotFound(folder.name)
        }
        controller.ensureStarted()
        guard let url = SiriLibraryStore.shared.url(forStableID: folder.id) else {
            throw MelodeeSiriError.folderNotFound(folder.name)
        }
        let files = fileManager.playableFiles(in: url).filter { !$0.isEvicted() }
        guard !files.isEmpty else {
            throw MelodeeSiriError.folderEmpty(folder.name)
        }
        try controller.playFiles(files, shuffle: shuffle)
        return .result(value: controller.nowPlayingSnapshot())
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct QueueMelodeeTrackIntent {
    static let title: LocalizedStringResource = "Add Media File to Melodee Queue"
    static let description = IntentDescription(
        "Adds an audio or video file from Melodee's library to the playback queue, either up next or at the end.",
        categoryName: "Queue",
        searchKeywords: ["queue", "up next", "play next", "play last", "add to queue"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Media File", description: "The audio or video file from Melodee's library to add to the queue")
    var file: MediaFileEntity

    @Parameter(title: "Position", description: "Where to place the track in Melodee's queue: next or last", default: .next)
    var position: QueuePositionOption

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$file) to Melodee queue (\(\.$position))")
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<NowPlayingSnapshot> {
        guard let controller = SiriPlaybackBridge.shared.controller else {
            throw MelodeeSiriError.nothingPlaying
        }
        controller.ensureStarted()
        guard let fsFile = SiriLibraryStore.shared.fsFile(forStableID: file.id) else {
            throw MelodeeSiriError.fileNotFound(file.title)
        }
        if fsFile.isEvicted() {
            throw MelodeeSiriError.fileEvicted(file.title)
        }
        try controller.queueFile(fsFile, position: position)
        return .result(value: controller.nowPlayingSnapshot())
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct ControlMelodeePlaybackIntent {
    static let title: LocalizedStringResource = "Control Melodee Playback"
    static let description = IntentDescription(
        "Controls playback in Melodee, including play, pause, stop, next or previous track, and skipping forward or backward.",
        categoryName: "Playback",
        searchKeywords: ["pause", "resume", "stop", "skip", "next", "previous", "rewind", "fast forward"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Action", description: "The playback command to run in Melodee")
    var action: PlaybackControlAction

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$action) in Melodee")
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<NowPlayingSnapshot> {
        guard let controller = SiriPlaybackBridge.shared.controller else {
            throw MelodeeSiriError.nothingPlaying
        }
        controller.ensureStarted()
        try controller.performControl(action)
        return .result(value: controller.nowPlayingSnapshot())
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct SeekMelodeePlaybackIntent {
    static let title: LocalizedStringResource = "Seek in Melodee"
    static let description = IntentDescription(
        "Jumps to an exact timestamp or shifts forward or backward by a number of seconds in Melodee's currently playing track.",
        categoryName: "Playback",
        searchKeywords: ["seek", "jump", "timestamp", "scrub", "forward", "backward", "seconds"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Target Seconds", description: "Absolute playback position in seconds from the start of the track, such as 90 for 1:30. Leave empty when using Relative Offset.")
    var targetSeconds: Double?

    @Parameter(title: "Relative Offset Seconds", description: "Seconds to move relative to the current position; positive moves forward and negative moves backward, such as 30 or -15. Leave empty when using Target Seconds.")
    var offsetSeconds: Double?

    static var parameterSummary: some ParameterSummary {
        Summary("Seek in Melodee") {
            \.$targetSeconds
            \.$offsetSeconds
        }
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<NowPlayingSnapshot> {
        guard let controller = SiriPlaybackBridge.shared.controller else {
            throw MelodeeSiriError.nothingPlaying
        }
        controller.ensureStarted()
        try controller.seek(toSeconds: targetSeconds, byOffsetSeconds: offsetSeconds)
        return .result(value: controller.nowPlayingSnapshot())
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct SetMelodeeRepeatModeIntent {
    static let title: LocalizedStringResource = "Set Melodee Repeat Mode"
    static let description = IntentDescription(
        "Changes Melodee's repeat mode to off, repeat one track, or repeat the entire queue.",
        categoryName: "Playback",
        searchKeywords: ["repeat", "loop", "repeat one", "repeat all"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Repeat Mode", description: "Whether Melodee should turn repeat off, repeat the current track, or repeat the full queue")
    var mode: RepeatModeOption

    static var parameterSummary: some ParameterSummary {
        Summary("Set Melodee repeat mode to \(\.$mode)")
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<NowPlayingSnapshot> {
        guard let controller = SiriPlaybackBridge.shared.controller else {
            throw MelodeeSiriError.nothingPlaying
        }
        controller.ensureStarted()
        controller.setRepeatMode(mode.repeatMode)
        return .result(value: controller.nowPlayingSnapshot())
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct SetLevelVolumeIntent {
    static let title: LocalizedStringResource = "Set Melodee Level Volume"
    static let description = IntentDescription(
        "Turns Melodee's Level Volume loudness leveling on or off to keep volume consistent across tracks.",
        categoryName: "Audio",
        searchKeywords: ["level volume", "sound check", "normalize", "loudness", "volume leveling"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Enabled", description: "True to turn Level Volume loudness leveling on, false to turn it off")
    var enabled: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Set Melodee Level Volume to \(\.$enabled)")
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<NowPlayingSnapshot> {
        guard let controller = SiriPlaybackBridge.shared.controller else {
            throw MelodeeSiriError.nothingPlaying
        }
        controller.ensureStarted()
        controller.setLevelVolume(enabled: enabled)
        return .result(value: controller.nowPlayingSnapshot())
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct GetMelodeeNowPlayingIntent {
    static let title: LocalizedStringResource = "Get Melodee Now Playing"
    static let description = IntentDescription(
        "Returns the track currently loaded or playing in Melodee along with playback position, queue size, repeat mode, and Level Volume status.",
        categoryName: "Playback",
        searchKeywords: ["now playing", "current track", "what's playing", "status", "queue"]
    )
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some ReturnsValue<NowPlayingSnapshot> {
        guard let controller = SiriPlaybackBridge.shared.controller else {
            return .result(value: NowPlayingSnapshot())
        }
        controller.ensureStarted()
        return .result(value: controller.nowPlayingSnapshot())
    }
}

// MARK: - Tag Inspection & Editing Tools (iOS, iPadOS, macOS)

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct GetTrackTagsIntent {
    static let title: LocalizedStringResource = "Get Audio Tags in Melodee"
    static let description = IntentDescription(
        "Reads the embedded audio metadata tags (title, artist, album, album artist, genre, composer, track number, disc number) of a Melodee audio file.",
        categoryName: "Metadata",
        searchKeywords: ["tags", "metadata", "id3", "info", "artist", "album", "genre"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Media File", description: "The audio file in Melodee whose embedded tags should be read")
    var file: MediaFileEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Get audio tags for \(\.$file)")
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<TrackTagInfo> {
        SiriPlaybackBridge.shared.controller?.ensureStarted()
        guard let fsFile = SiriLibraryStore.shared.fsFile(forStableID: file.id) else {
            throw MelodeeSiriError.fileNotFound(file.title)
        }
        if fsFile.isEvicted() {
            throw MelodeeSiriError.fileEvicted(file.title)
        }
        guard fsFile.type == .audio else {
            throw MelodeeSiriError.fileNotTaggable(file.title)
        }
        let audio = AudioFile.read(for: fsFile)
        return .result(value: TrackTagInfo(
            title: audio?.title,
            artist: audio?.artist,
            album: audio?.albumTitle,
            albumArtist: audio?.albumArtist,
            genre: audio?.genre,
            composer: audio?.composer,
            trackNumber: audio?.trackNumber,
            discNumber: audio?.discNumber
        ))
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct UpdateTrackTagsIntent {
    static let title: LocalizedStringResource = "Update Audio Tags in Melodee"
    static let description = IntentDescription(
        "Edits and saves embedded metadata tags on an audio file in Melodee. Only fields provided in the changes are overwritten; omitted fields stay unchanged.",
        categoryName: "Metadata",
        searchKeywords: ["edit tags", "update metadata", "retag", "rename track", "change genre", "change artist"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Media File", description: "The audio file in Melodee whose embedded tags will be updated")
    var file: MediaFileEntity

    @Parameter(title: "Tag Changes", description: "The tag fields to update, such as title, artist, album, album artist, genre, composer, year, or track number. Omit any field that should remain unchanged.")
    var changes: TrackTagUpdate

    static var parameterSummary: some ParameterSummary {
        Summary("Update tags on \(\.$file) with \(\.$changes)")
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<TrackTagInfo> {
        SiriPlaybackBridge.shared.controller?.ensureStarted()
        guard changes.hasChanges else {
            throw MelodeeSiriError.tagUpdateEmpty
        }
        guard let fsFile = SiriLibraryStore.shared.fsFile(forStableID: file.id) else {
            throw MelodeeSiriError.fileNotFound(file.title)
        }
        if fsFile.isEvicted() {
            throw MelodeeSiriError.fileEvicted(file.title)
        }
        guard fsFile.isTaggableAudio() else {
            throw MelodeeSiriError.fileNotTaggable(file.title)
        }

        let existing = await Task.detached(priority: .userInitiated) {
            TagSnapshot.read(paths: [fsFile.path]).map { Tag(from: $0) } ?? Tag()
        }.value

        var updated = existing
        if let title = changes.title { updated.title = title }
        if let artist = changes.artist { updated.artist = artist }
        if let album = changes.album { updated.album = album }
        if let albumArtist = changes.albumArtist { updated.albumArtist = albumArtist }
        if let genre = changes.genre { updated.genre = genre }
        if let composer = changes.composer { updated.composer = composer }
        if let year = changes.year { updated.year = String(year) }
        if let trackNumber = changes.trackNumber { updated.track = String(trackNumber) }

        let saved = await TagFileIO.save(updated, to: fsFile, albumArtRemoved: false)
        guard saved else {
            throw MelodeeSiriError.tagSaveFailed(file.title)
        }

        SiriPlaybackBridge.shared.controller?.notifyFileChangedOnDisk(atPath: fsFile.path)
        await SiriLibraryStore.shared.reindexMediaFile(fsFile)

        let audio = AudioFile.read(for: fsFile)
        return .result(value: TrackTagInfo(
            title: audio?.title,
            artist: audio?.artist,
            album: audio?.albumTitle,
            albumArtist: audio?.albumArtist,
            genre: audio?.genre,
            composer: audio?.composer,
            trackNumber: audio?.trackNumber,
            discNumber: audio?.discNumber
        ))
    }
}
