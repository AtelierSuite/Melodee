import AppIntents
import CoreSpotlight
import Foundation

// MARK: - iOS Entities & Enums

@available(iOS 27.3, visionOS 27.3, *)
struct PlaylistEntity: AppEntity, IndexedEntity {

    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(
        name: "Melodee Playlist",
        numericFormat: "\(placeholder: .int) Melodee playlists"
    )
    static let defaultQuery = PlaylistEntityQuery()

    var id: String

    @Property(title: "Name", description: "The playlist's display name", indexingKey: \.displayName)
    var name: String

    @Property(title: "Folder", description: "The library folder where this playlist file is stored")
    var folderName: String

    @Property(title: "Track Count", description: "Number of tracks saved in this playlist")
    var trackCount: Int

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: "\(folderName) · \(trackCount) tracks"
        )
    }

    init(id: String, name: String, folderName: String, trackCount: Int) {
        self.id = id
        self.name = name
        self.folderName = folderName
        self.trackCount = trackCount
    }
}

@available(iOS 27.3, visionOS 27.3, *)
struct PlaylistEntityQuery: IndexedEntityQuery {

    @MainActor
    func entities(for identifiers: [PlaylistEntity.ID]) async throws -> [PlaylistEntity] {
        MelodeeIOSSiriBridge.shared.ensureStarted()
        return identifiers.compactMap { id in
            guard let url = SiriLibraryStore.shared.url(forStableID: id) else { return nil }
            return MelodeeIOSSiriBridge.shared.playlistEntity(forURL: url)
        }
    }

    func reindexEntities(
        for identifiers: [PlaylistEntity.ID],
        indexDescription: CSSearchableIndexDescription
    ) async throws {
        let items = try await entities(for: identifiers)
        try await CSSearchableIndex.default().indexAppEntities(items)
    }

    func reindexAllEntities(indexDescription: CSSearchableIndexDescription) async throws {
        let roots = await MainActor.run {
            MelodeeIOSSiriBridge.shared.ensureStarted()
            return SiriLibraryStore.shared.libraryRoots()
        }
        let items = await Task.detached(priority: .utility) {
            MelodeeIOSSiriBridge.allPlaylistEntities(roots: roots)
        }.value
        try await CSSearchableIndex.default().indexAppEntities(items)
    }
}

@available(iOS 27.3, visionOS 27.3, *)
enum EQPresetOption: String, AppEnum {
    case flat
    case bassBoost
    case vocal
    case trebleBoost
    case loudness

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Equalizer Preset"

    static let caseDisplayRepresentations: [EQPresetOption: DisplayRepresentation] = [
        .flat: DisplayRepresentation(title: "Flat", subtitle: "Neutral response with no frequency boost or cut"),
        .bassBoost: DisplayRepresentation(title: "Bass Boost", subtitle: "Emphasizes low bass frequencies"),
        .vocal: DisplayRepresentation(title: "Vocal", subtitle: "Enhances speech and vocal clarity with a low-cut filter"),
        .trebleBoost: DisplayRepresentation(title: "Treble Boost", subtitle: "Brightens high frequencies"),
        .loudness: DisplayRepresentation(title: "Loudness", subtitle: "Boosts bass and treble for fuller low-volume listening")
    ]

    var eqPreset: EQPreset {
        switch self {
        case .flat: .flat
        case .bassBoost: .bassBoost
        case .vocal: .vocal
        case .trebleBoost: .trebleBoost
        case .loudness: .loudness
        }
    }
}

@available(iOS 27.3, visionOS 27.3, *)
enum PlaybackSpeedOption: String, AppEnum {
    case half = "0.5"
    case threeQuarters = "0.75"
    case normal = "1.0"
    case oneAndAQuarter = "1.25"
    case oneAndAHalf = "1.5"
    case oneAndThreeQuarters = "1.75"
    case double = "2.0"

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Playback Speed"

    static let caseDisplayRepresentations: [PlaybackSpeedOption: DisplayRepresentation] = [
        .half: DisplayRepresentation(title: "0.5×", subtitle: "Half speed"),
        .threeQuarters: DisplayRepresentation(title: "0.75×", subtitle: "Three-quarter speed"),
        .normal: DisplayRepresentation(title: "1×", subtitle: "Normal playback speed"),
        .oneAndAQuarter: DisplayRepresentation(title: "1.25×", subtitle: "Slightly faster, ideal for spoken word"),
        .oneAndAHalf: DisplayRepresentation(title: "1.5×", subtitle: "One and a half times speed"),
        .oneAndThreeQuarters: DisplayRepresentation(title: "1.75×", subtitle: "One and three-quarter times speed"),
        .double: DisplayRepresentation(title: "2×", subtitle: "Double speed")
    ]

    var speedValue: Double {
        Double(rawValue) ?? PlaybackSpeed.normal
    }
}

@available(iOS 27.3, visionOS 27.3, *)
enum PlaybackModeOption: String, AppEnum {
    case exclusive
    case mixed

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Audio Playback Mode"

    static let caseDisplayRepresentations: [PlaybackModeOption: DisplayRepresentation] = [
        .exclusive: DisplayRepresentation(title: "Exclusive", subtitle: "Melodee takes over audio and appears in system Now Playing controls"),
        .mixed: DisplayRepresentation(title: "Mixed", subtitle: "Melodee plays alongside audio from other apps with its own mix volume")
    ]

    var playbackMode: PlaybackMode {
        switch self {
        case .exclusive: .exclusive
        case .mixed: .mixed
        }
    }

    init(playbackMode: PlaybackMode) {
        switch playbackMode {
        case .exclusive: self = .exclusive
        case .mixed: self = .mixed
        }
    }
}

@available(iOS 27.3, visionOS 27.3, *)
enum QueueMaintenanceAction: String, AppEnum {
    case shuffleUpcoming
    case clearPlayed
    case clearUpcoming

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Queue Action"

    static let caseDisplayRepresentations: [QueueMaintenanceAction: DisplayRepresentation] = [
        .shuffleUpcoming: DisplayRepresentation(title: "Shuffle Upcoming Tracks", subtitle: "Randomizes the tracks queued after the currently playing track"),
        .clearPlayed: DisplayRepresentation(title: "Clear Played Tracks", subtitle: "Removes tracks before the current track from the queue"),
        .clearUpcoming: DisplayRepresentation(title: "Clear Upcoming Tracks", subtitle: "Removes tracks after the current track from the queue")
    ]
}

@available(iOS 27.3, visionOS 27.3, *)
struct AudioSettingsSnapshot: TransientAppEntity {

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Melodee Audio Settings"

    @Property(title: "Equalizer Enabled", description: "Whether Melodee's 6-band graphic equalizer is active")
    var equalizerEnabled: Bool

    @Property(title: "Playback Speed", description: "Current playback speed multiplier, where 1.0 is normal speed")
    var playbackSpeed: Double

    @Property(title: "Playback Mode", description: "Whether Melodee plays exclusively or mixes with other apps' audio")
    var playbackMode: PlaybackModeOption

    @Property(title: "Mix Volume Percent", description: "Melodee's volume percentage (0 to 100) when playing in mixed mode alongside other apps")
    var mixVolumePercent: Int

    @Property(title: "Level Volume Enabled", description: "Whether loudness leveling (Level Volume) is turned on")
    var levelVolumeEnabled: Bool

    var displayRepresentation: DisplayRepresentation {
        let eqText = equalizerEnabled ? "EQ On" : "EQ Off"
        let speedText = PlaybackSpeed.label(for: playbackSpeed)
        return DisplayRepresentation(
            title: "Melodee Audio Settings",
            subtitle: "\(eqText) · \(speedText) · \(playbackMode == .mixed ? "Mixed \(mixVolumePercent)%" : "Exclusive")"
        )
    }

    init() {
        self.equalizerEnabled = false
        self.playbackSpeed = PlaybackSpeed.normal
        self.playbackMode = .exclusive
        self.mixVolumePercent = 100
        self.levelVolumeEnabled = false
    }

    @MainActor
    static func current() -> AudioSettingsSnapshot {
        let player = AppServices.shared.mediaPlayerManager
        var snapshot = AudioSettingsSnapshot()
        snapshot.equalizerEnabled = UserDefaults.standard.bool(forKey: NPEqualizerSheet.isEnabledKey)
        snapshot.playbackSpeed = player.playbackSpeed
        snapshot.playbackMode = PlaybackModeOption(playbackMode: player.playbackMode)
        snapshot.mixVolumePercent = Int((player.mixVolume * 100).rounded())
        snapshot.levelVolumeEnabled = player.levelVolume.isOn
        return snapshot
    }
}

// MARK: - Playlist Tools

@available(iOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct PlayMelodeePlaylistIntent {
    static let title: LocalizedStringResource = "Play Playlist in Melodee"
    static let description = IntentDescription(
        "Plays a saved Melodee playlist (.mpl) from the user's library, optionally shuffled.",
        categoryName: "Playlists",
        searchKeywords: ["playlist", "play playlist", "mpl", "shuffle playlist"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Playlist", description: "The Melodee playlist to play")
    var playlist: PlaylistEntity

    @Parameter(title: "Shuffle", description: "Whether to shuffle the playlist tracks before starting playback", default: false)
    var shuffle: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Play \(\.$playlist) in Melodee") {
            \.$shuffle
        }
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<NowPlayingSnapshot> {
        MelodeeIOSSiriBridge.shared.ensureStarted()
        guard let url = SiriLibraryStore.shared.url(forStableID: playlist.id),
              let loaded = PlaylistManager.load(from: url) else {
            throw MelodeeSiriError.playlistNotFound(playlist.name)
        }
        let baseURL = PlaylistManager.directoryURL(for: url)
        let files = loaded.files.compactMap { $0.resolve(relativeTo: baseURL) }.filter { $0.isPlayableMedia() && !$0.isEvicted() }
        guard !files.isEmpty else {
            throw MelodeeSiriError.playlistEmpty(playlist.name)
        }
        try MelodeeIOSSiriBridge.shared.playFiles(files, shuffle: shuffle)
        return .result(value: MelodeeIOSSiriBridge.shared.nowPlayingSnapshot())
    }
}

@available(iOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct CreateMelodeePlaylistIntent {
    static let title: LocalizedStringResource = "Create Playlist in Melodee"
    static let description = IntentDescription(
        "Creates a new Melodee playlist (.mpl) from specified library tracks, or from the current playback queue when no tracks are specified.",
        categoryName: "Playlists",
        searchKeywords: ["create playlist", "new playlist", "save queue as playlist", "make playlist"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Name", description: "Display name for the new playlist")
    var name: String

    @Parameter(title: "Tracks", description: "Media files to include in the playlist. Leave empty to save Melodee's current playback queue as a playlist.")
    var tracks: [MediaFileEntity]?

    @Parameter(title: "Folder", description: "Optional library folder where the playlist file should be saved. Defaults to the common folder of the tracks or Melodee's Documents folder.")
    var folder: LibraryFolderEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Create Melodee playlist \(\.$name)") {
            \.$tracks
            \.$folder
        }
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<PlaylistEntity> {
        MelodeeIOSSiriBridge.shared.ensureStarted()
        let services = AppServices.shared

        let savedURL: URL?
        if let tracks, !tracks.isEmpty {
            let fsFiles = tracks.compactMap { SiriLibraryStore.shared.fsFile(forStableID: $0.id) }.filter { $0.isPlayableMedia() }
            guard !fsFiles.isEmpty else { throw MelodeeSiriError.playlistEmpty(name) }

            let directoryURL: URL
            if let folder, let url = SiriLibraryStore.shared.url(forStableID: folder.id) {
                directoryURL = url
            } else if let docs = services.fileManager.documentsDirectoryURL {
                directoryURL = docs
            } else {
                throw MelodeeSiriError.playlistSaveFailed(name)
            }
            savedURL = try? PlaylistManager.create(name: name, in: directoryURL, audioFiles: fsFiles)
        } else {
            let roots = SiriLibraryStore.shared.libraryRoots().map(\.url)
            guard !services.mediaPlayerManager.queue.isEmpty else {
                throw MelodeeSiriError.queueEmpty
            }
            savedURL = try? services.mediaPlayerManager.saveQueueAsPlaylist(named: name, rootDirectoryURLs: roots)
        }

        guard let savedURL, let entity = MelodeeIOSSiriBridge.shared.playlistEntity(forURL: savedURL) else {
            throw MelodeeSiriError.playlistSaveFailed(name)
        }
        await MelodeeIOSSiriBridge.shared.reindexPlaylist(at: savedURL)
        return .result(value: entity)
    }
}

@available(iOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct AddTracksToPlaylistIntent {
    static let title: LocalizedStringResource = "Add Tracks to Melodee Playlist"
    static let description = IntentDescription(
        "Appends one or more media files from Melodee's library to an existing Melodee playlist.",
        categoryName: "Playlists",
        searchKeywords: ["add to playlist", "append playlist", "save track to playlist"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Tracks", description: "One or more Melodee media files to add to the playlist")
    var tracks: [MediaFileEntity]

    @Parameter(title: "Playlist", description: "The existing Melodee playlist to append the tracks to")
    var playlist: PlaylistEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$tracks) to \(\.$playlist)")
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<PlaylistEntity> {
        MelodeeIOSSiriBridge.shared.ensureStarted()
        guard let url = SiriLibraryStore.shared.url(forStableID: playlist.id),
              var loaded = PlaylistManager.load(from: url) else {
            throw MelodeeSiriError.playlistNotFound(playlist.name)
        }
        let baseURL = PlaylistManager.directoryURL(for: url)
        let fsFiles = tracks.compactMap { SiriLibraryStore.shared.fsFile(forStableID: $0.id) }.filter { $0.isPlayableMedia() }
        guard !fsFiles.isEmpty else {
            throw MelodeeSiriError.playlistEmpty(playlist.name)
        }
        for file in fsFiles {
            if let relative = PlaylistManager.relativePath(from: baseURL, to: URL(filePath: file.path)) {
                loaded.files.append(PlaylistFile(relativePath: relative))
            }
        }
        do {
            try PlaylistManager.save(loaded, to: url)
        } catch {
            throw MelodeeSiriError.playlistSaveFailed(playlist.name)
        }
        await MelodeeIOSSiriBridge.shared.reindexPlaylist(at: url)
        guard let updated = MelodeeIOSSiriBridge.shared.playlistEntity(forURL: url) else {
            throw MelodeeSiriError.playlistSaveFailed(playlist.name)
        }
        return .result(value: updated)
    }
}

// MARK: - Audio Shaping & Queue Tools (iOS / iPadOS)

@available(iOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct SetEqualizerIntent {
    static let title: LocalizedStringResource = "Set Melodee Equalizer"
    static let description = IntentDescription(
        "Turns Melodee's 6-band graphic equalizer on or off, and optionally applies a built-in preset such as Bass Boost, Vocal, Treble Boost, Loudness, or Flat.",
        categoryName: "Audio",
        searchKeywords: ["equalizer", "eq", "bass boost", "vocal", "treble", "loudness", "sound"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Enabled", description: "True to enable Melodee's equalizer, false to bypass it")
    var enabled: Bool

    @Parameter(title: "Preset", description: "Optional equalizer preset to apply. Leave empty to keep the user's current equalizer band settings.")
    var preset: EQPresetOption?

    static var parameterSummary: some ParameterSummary {
        Summary("Set Melodee equalizer to \(\.$enabled)") {
            \.$preset
        }
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<AudioSettingsSnapshot> {
        MelodeeIOSSiriBridge.shared.ensureStarted()
        let bands: [EQBand]
        if let preset {
            bands = preset.eqPreset.bands
            EQBand.saved = bands
        } else {
            bands = EQBand.saved
        }
        UserDefaults.standard.set(enabled, forKey: NPEqualizerSheet.isEnabledKey)
        AppServices.shared.mediaPlayerManager.applyEqualizer(bands: bands, isEnabled: enabled)
        return .result(value: AudioSettingsSnapshot.current())
    }
}

@available(iOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct SetPlaybackSpeedIntent {
    static let title: LocalizedStringResource = "Set Melodee Playback Speed"
    static let description = IntentDescription(
        "Changes Melodee's audio and video playback speed without changing pitch, from 0.5× to 2×.",
        categoryName: "Audio",
        searchKeywords: ["speed", "playback speed", "faster", "slower", "tempo", "1.25x", "1.5x"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Speed", description: "Playback speed multiplier to apply in Melodee")
    var speed: PlaybackSpeedOption

    static var parameterSummary: some ParameterSummary {
        Summary("Set Melodee playback speed to \(\.$speed)")
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<AudioSettingsSnapshot> {
        MelodeeIOSSiriBridge.shared.ensureStarted()
        AppServices.shared.mediaPlayerManager.playbackSpeed = speed.speedValue
        return .result(value: AudioSettingsSnapshot.current())
    }
}

@available(iOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct SetPlaybackModeIntent {
    static let title: LocalizedStringResource = "Set Melodee Audio Mode"
    static let description = IntentDescription(
        "Switches Melodee between Exclusive mode and Mixed mode (playing alongside other apps' audio), and optionally sets the mixed audio volume percentage.",
        categoryName: "Audio",
        searchKeywords: ["mixed mode", "exclusive mode", "mix audio", "background audio", "mix volume", "play alongside"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Mode", description: "Exclusive takes over system audio; Mixed plays alongside other apps")
    var mode: PlaybackModeOption

    @Parameter(title: "Mix Volume Percent", description: "Optional playback volume percentage (0 to 100) for Mixed mode. Leave empty to keep the current mix volume.")
    var mixVolumePercent: Int?

    static var parameterSummary: some ParameterSummary {
        Summary("Set Melodee audio mode to \(\.$mode)") {
            \.$mixVolumePercent
        }
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<AudioSettingsSnapshot> {
        MelodeeIOSSiriBridge.shared.ensureStarted()
        let player = AppServices.shared.mediaPlayerManager
        if let mixVolumePercent {
            guard (0...100).contains(mixVolumePercent) else {
                throw MelodeeSiriError.invalidVolume
            }
            player.mixVolume = Float(mixVolumePercent) / 100.0
        }
        player.playbackMode = mode.playbackMode
        return .result(value: AudioSettingsSnapshot.current())
    }
}

@available(iOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct ManageMelodeeQueueIntent {
    static let title: LocalizedStringResource = "Manage Melodee Queue"
    static let description = IntentDescription(
        "Shuffles upcoming tracks, clears already-played tracks, or clears upcoming tracks in Melodee's playback queue.",
        categoryName: "Queue",
        searchKeywords: ["shuffle queue", "clear queue", "clear upcoming", "clear played", "queue"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Action", description: "Which queue maintenance operation to run in Melodee")
    var action: QueueMaintenanceAction

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$action) in Melodee")
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<NowPlayingSnapshot> {
        MelodeeIOSSiriBridge.shared.ensureStarted()
        let player = AppServices.shared.mediaPlayerManager
        guard !player.queue.isEmpty else { throw MelodeeSiriError.queueEmpty }
        switch action {
        case .shuffleUpcoming:
            player.shuffleUpcomingTracks()
        case .clearPlayed:
            player.clearPlayedTracks()
        case .clearUpcoming:
            player.clearUpcomingTracks()
        }
        return .result(value: MelodeeIOSSiriBridge.shared.nowPlayingSnapshot())
    }
}

@available(iOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct GetRecentlyPlayedIntent {
    static let title: LocalizedStringResource = "Get Recently Played in Melodee"
    static let description = IntentDescription(
        "Returns the most recently played media files in Melodee, ordered from most recent to oldest.",
        categoryName: "Playback",
        searchKeywords: ["recent", "recently played", "history", "last played"]
    )
    static let openAppWhenRun: Bool = false

    @Parameter(title: "Limit", description: "Maximum number of recently played tracks to return, between 1 and 20", default: 10)
    var limit: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Get up to \(\.$limit) recently played tracks in Melodee")
    }

    @MainActor
    func perform() async throws -> some ReturnsValue<[MediaFileEntity]> {
        MelodeeIOSSiriBridge.shared.ensureStarted()
        let clampedLimit = min(max(limit, 1), 20)
        let files = AppServices.shared.mediaPlayerManager.stateStore?.recentlyPlayedFiles() ?? []
        let entities = files.prefix(clampedLimit).compactMap { SiriLibraryStore.shared.mediaEntity(for: $0) }
        return .result(value: entities)
    }
}

@available(iOS 27.3, visionOS 27.3, *)
@AppIntent(.tool)
struct GetAudioSettingsIntent {
    static let title: LocalizedStringResource = "Get Melodee Audio Settings"
    static let description = IntentDescription(
        "Returns Melodee's current equalizer state, playback speed, exclusive or mixed audio mode, mix volume, and Level Volume status.",
        categoryName: "Audio",
        searchKeywords: ["audio settings", "equalizer status", "speed", "mixed mode", "level volume"]
    )
    static let openAppWhenRun: Bool = false

    @MainActor
    func perform() async throws -> some ReturnsValue<AudioSettingsSnapshot> {
        MelodeeIOSSiriBridge.shared.ensureStarted()
        return .result(value: AudioSettingsSnapshot.current())
    }
}
