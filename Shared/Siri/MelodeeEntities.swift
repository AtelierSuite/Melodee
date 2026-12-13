import AppIntents
import CoreSpotlight
import Foundation

// MARK: - MediaFileEntity

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
struct MediaFileEntity: AppEntity, IndexedEntity {

    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(
        name: "Media File",
        numericFormat: "\(placeholder: .int) media files"
    )
    static let defaultQuery = MediaFileEntityQuery()

    var id: String

    @Property(title: "Title", description: "The track title from audio tags, or the file name without extension", indexingKey: \.displayName)
    var title: String

    @Property(title: "File Name", description: "The file name on disk without its extension")
    var fileName: String

    @Property(title: "Artist", description: "The performing artist from audio tags, if available")
    var artist: String?

    @Property(title: "Album", description: "The album title from audio tags, if available")
    var album: String?

    @Property(title: "Genre", description: "The musical genre from audio tags, if available")
    var genre: String?

    @Property(title: "Folder", description: "The name of the folder containing this media file")
    var folderName: String

    @Property(title: "Media Type", description: "Whether this file is an audio track or a video file")
    var mediaKind: MediaKindOption

    @Property(title: "Downloaded Locally", description: "Whether the file is downloaded on this device and ready to play immediately rather than stored only in iCloud")
    var isDownloaded: Bool

    @ComputedProperty(title: "Authors", description: "Artist name for Spotlight indexing", indexingKey: \.authorNames)
    var indexedAuthors: [String] {
        artist.map { [$0] } ?? []
    }

    @ComputedProperty(title: "Alternate Names", description: "File name when different from the tag title, for Spotlight matching", indexingKey: \.alternateNames)
    var alternateNames: [String] {
        fileName.caseInsensitiveCompare(title) == .orderedSame ? [] : [fileName]
    }

    var displayRepresentation: DisplayRepresentation {
        let subtitleParts = [artist, album].compactMap { $0 }
        let subtitleText = subtitleParts.isEmpty ? folderName : subtitleParts.joined(separator: " — ")
        return DisplayRepresentation(
            title: "\(title)",
            subtitle: "\(subtitleText)"
        )
    }

    init(
        id: String,
        title: String,
        fileName: String,
        artist: String?,
        album: String?,
        genre: String?,
        folderName: String,
        mediaKind: MediaKindOption,
        isDownloaded: Bool
    ) {
        self.id = id
        self.title = title
        self.fileName = fileName
        self.artist = artist
        self.album = album
        self.genre = genre
        self.folderName = folderName
        self.mediaKind = mediaKind
        self.isDownloaded = isDownloaded
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
struct MediaFileEntityQuery: IndexedEntityQuery {

    @MainActor
    func entities(for identifiers: [MediaFileEntity.ID]) async throws -> [MediaFileEntity] {
        let store = SiriLibraryStore.shared
        return identifiers.compactMap { id in
            guard let file = store.fsFile(forStableID: id) else { return nil }
            return store.mediaEntity(for: file)
        }
    }

    func reindexEntities(
        for identifiers: [MediaFileEntity.ID],
        indexDescription: CSSearchableIndexDescription
    ) async throws {
        let items = try await entities(for: identifiers)
        try await CSSearchableIndex.default().indexAppEntities(items)
    }

    func reindexAllEntities(indexDescription: CSSearchableIndexDescription) async throws {
        let roots = await MainActor.run { SiriLibraryStore.shared.libraryRoots() }
        let items = await Task.detached(priority: .utility) {
            SiriLibraryStore.scanLibrary(roots: roots, includeMedia: true).media
        }.value
        try await CSSearchableIndex.default().indexAppEntities(items)
    }
}

// MARK: - LibraryFolderEntity

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
struct LibraryFolderEntity: AppEntity, IndexedEntity {

    static let typeDisplayRepresentation: TypeDisplayRepresentation = TypeDisplayRepresentation(
        name: "Library Folder",
        numericFormat: "\(placeholder: .int) library folders"
    )
    static let defaultQuery = LibraryFolderEntityQuery()

    var id: String

    @Property(title: "Name", description: "The folder's name in Melodee's library", indexingKey: \.displayName)
    var name: String

    @Property(title: "Location", description: "The storage location containing this folder, such as On This Device, iCloud Drive, or a linked external folder")
    var location: String

    @Property(title: "Track Count", description: "Number of playable audio and video files inside this folder and its subfolders")
    var trackCount: Int

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: "\(location) · \(trackCount) tracks"
        )
    }

    init(id: String, name: String, location: String, trackCount: Int) {
        self.id = id
        self.name = name
        self.location = location
        self.trackCount = trackCount
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
struct LibraryFolderEntityQuery: IndexedEntityQuery {

    @MainActor
    func entities(for identifiers: [LibraryFolderEntity.ID]) async throws -> [LibraryFolderEntity] {
        let store = SiriLibraryStore.shared
        return identifiers.compactMap { id in
            guard let url = store.url(forStableID: id) else { return nil }
            return store.folderEntity(forURL: url)
        }
    }

    func reindexEntities(
        for identifiers: [LibraryFolderEntity.ID],
        indexDescription: CSSearchableIndexDescription
    ) async throws {
        let items = try await entities(for: identifiers)
        try await CSSearchableIndex.default().indexAppEntities(items)
    }

    func reindexAllEntities(indexDescription: CSSearchableIndexDescription) async throws {
        let roots = await MainActor.run { SiriLibraryStore.shared.libraryRoots() }
        let items = await Task.detached(priority: .utility) {
            SiriLibraryStore.scanLibrary(roots: roots, includeMedia: false).folders
        }.value
        try await CSSearchableIndex.default().indexAppEntities(items)
    }
}

// MARK: - Transient & Generable Entities

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
struct NowPlayingSnapshot: TransientAppEntity {

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Now Playing Status"

    @Property(title: "Title", description: "Title of the currently loaded track, or empty when nothing is loaded")
    var title: String

    @Property(title: "Artist", description: "Performing artist of the currently loaded track, if available")
    var artist: String?

    @Property(title: "Album", description: "Album name of the currently loaded track, if available")
    var album: String?

    @Property(title: "Playing", description: "Whether playback is currently active and not paused")
    var isPlaying: Bool

    @Property(title: "Elapsed Seconds", description: "Current playback position in whole seconds, if available")
    var elapsedSeconds: Int?

    @Property(title: "Duration Seconds", description: "Total duration of the current track in whole seconds, if available")
    var durationSeconds: Int?

    @Property(title: "Queue Count", description: "Total number of tracks currently in Melodee's playback queue")
    var queueCount: Int

    @Property(title: "Repeat Mode", description: "Current repeat mode for Melodee's playback queue")
    var repeatMode: RepeatModeOption

    @Property(title: "Level Volume Enabled", description: "Whether Melodee's loudness leveling (Level Volume) is turned on")
    var levelVolumeEnabled: Bool

    var displayRepresentation: DisplayRepresentation {
        let state = isPlaying ? "Playing" : "Paused"
        if title.isEmpty {
            return DisplayRepresentation(title: "Nothing Playing", subtitle: "Queue empty")
        }
        let subtitle = [artist, state].compactMap { $0 }.joined(separator: " · ")
        return DisplayRepresentation(title: "\(title)", subtitle: "\(subtitle)")
    }

    init() {
        self.title = ""
        self.artist = nil
        self.album = nil
        self.isPlaying = false
        self.elapsedSeconds = nil
        self.durationSeconds = nil
        self.queueCount = 0
        self.repeatMode = .none
        self.levelVolumeEnabled = false
    }

    init(
        title: String,
        artist: String?,
        album: String?,
        isPlaying: Bool,
        elapsedSeconds: Int?,
        durationSeconds: Int?,
        queueCount: Int,
        repeatMode: RepeatModeOption,
        levelVolumeEnabled: Bool
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.isPlaying = isPlaying
        self.elapsedSeconds = elapsedSeconds
        self.durationSeconds = durationSeconds
        self.queueCount = queueCount
        self.repeatMode = repeatMode
        self.levelVolumeEnabled = levelVolumeEnabled
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
struct TrackTagInfo: TransientAppEntity {

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Track Metadata Tags"

    @Property(title: "Title", description: "Embedded track title tag, if present")
    var title: String?

    @Property(title: "Artist", description: "Embedded performing artist tag, if present")
    var artist: String?

    @Property(title: "Album", description: "Embedded album title tag, if present")
    var album: String?

    @Property(title: "Album Artist", description: "Embedded album artist tag, if present")
    var albumArtist: String?

    @Property(title: "Genre", description: "Embedded musical genre tag, if present")
    var genre: String?

    @Property(title: "Composer", description: "Embedded composer tag, if present")
    var composer: String?

    @Property(title: "Track Number", description: "Track number within the album, if present")
    var trackNumber: Int?

    @Property(title: "Disc Number", description: "Disc number within a multi-disc release, if present")
    var discNumber: Int?

    var displayRepresentation: DisplayRepresentation {
        let heading = title ?? "Untitled Track"
        let sub = [artist, album].compactMap { $0 }.joined(separator: " — ")
        return DisplayRepresentation(title: "\(heading)", subtitle: "\(sub)")
    }

    init() {}

    init(
        title: String?,
        artist: String?,
        album: String?,
        albumArtist: String?,
        genre: String?,
        composer: String?,
        trackNumber: Int?,
        discNumber: Int?
    ) {
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist
        self.genre = genre
        self.composer = composer
        self.trackNumber = trackNumber
        self.discNumber = discNumber
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
@AppEntity(.generable)
struct TrackTagUpdate {

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Track Tag Changes"

    @Property(title: "Title", description: "New track title to write, or leave empty to keep the existing title")
    var title: String?

    @Property(title: "Artist", description: "New performing artist name to write, or leave empty to keep the existing artist")
    var artist: String?

    @Property(title: "Album", description: "New album name to write, or leave empty to keep the existing album")
    var album: String?

    @Property(title: "Album Artist", description: "New album artist name to write, or leave empty to keep the existing album artist")
    var albumArtist: String?

    @Property(title: "Genre", description: "New musical genre to write, such as Jazz or Soundtrack, or leave empty to keep the existing genre")
    var genre: String?

    @Property(title: "Composer", description: "New composer name to write, or leave empty to keep the existing composer")
    var composer: String?

    @Property(title: "Year", description: "Release year as a four-digit number such as 2024, or leave empty to keep the existing year")
    var year: Int?

    @Property(title: "Track Number", description: "Track number on the album such as 3, or leave empty to keep the existing track number")
    var trackNumber: Int?

    var displayRepresentation: DisplayRepresentation {
        let updated = [
            title.map { "Title: \($0)" },
            artist.map { "Artist: \($0)" },
            album.map { "Album: \($0)" },
            genre.map { "Genre: \($0)" }
        ].compactMap { $0 }
        return DisplayRepresentation(
            title: "Tag Changes",
            subtitle: "\(updated.isEmpty ? "Metadata update" : updated.joined(separator: ", "))"
        )
    }

    init() {}

    var hasChanges: Bool {
        title != nil || artist != nil || album != nil || albumArtist != nil
            || genre != nil || composer != nil || year != nil || trackNumber != nil
    }
}
