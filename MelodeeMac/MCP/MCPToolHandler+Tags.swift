import AppKit
import Foundation
import MCP
import Prelude

/// The text tags that agents can read and write.
enum MCPTagField: String, CaseIterable {
    case title, artist, album
    case albumArtist = "album_artist"
    case year
    case track
    case trackTotal = "track_total"
    case disc
    case discTotal = "disc_total"
    case genre, composer, grouping, bpm, comment, lyrics
    case titleSort = "title_sort"
    case artistSort = "artist_sort"
    case albumSort = "album_sort"
    case albumArtistSort = "album_artist_sort"
    case composerSort = "composer_sort"
    case conductor, publisher, copyright
    case encodedBy = "encoded_by"

    var keyPath: WritableKeyPath<Tag, String?> {
        switch self {
        case .title: \.title
        case .artist: \.artist
        case .album: \.album
        case .albumArtist: \.albumArtist
        case .year: \.year
        case .track: \.track
        case .trackTotal: \.trackTotal
        case .disc: \.discNumber
        case .discTotal: \.discTotal
        case .genre: \.genre
        case .composer: \.composer
        case .grouping: \.grouping
        case .bpm: \.bpm
        case .comment: \.comment
        case .lyrics: \.lyrics
        case .titleSort: \.titleSortOrder
        case .artistSort: \.artistSortOrder
        case .albumSort: \.albumSortOrder
        case .albumArtistSort: \.albumArtistSortOrder
        case .composerSort: \.composerSortOrder
        case .conductor: \.conductor
        case .publisher: \.publisher
        case .copyright: \.copyright
        case .encodedBy: \.encodedBy
        }
    }
}

extension MCPToolHandler {

    func updateTags(_ arguments: MCPArguments) async throws -> CallTool.Result {
        let updates = try arguments.array("updates", of: "objects", limit: Self.maxItems, \.objectValue)
        guard let updates else { throw MCPToolError("updates is required.") }
        // Everything is checked before the first file is written
        let changes = try updates.map { update in
            let update = MCPArguments(values: update)
            let ids = try update.requiredIDs("file_ids", limit: Self.maxItems)
            guard let tags = update.values["tags"]?.objectValue, !tags.isEmpty else {
                throw MCPToolError("Each update needs a tags object with at least one tag.")
            }
            return (ids: ids, tag: try Self.tag(from: tags))
        }
        guard changes.reduce(0, { $0 + $1.ids.count }) <= Self.maxItems else {
            throw MCPToolError("One call can update up to \(Self.maxItems) files.")
        }
        return try await write(changes.flatMap { change in change.ids.map { ($0, change.tag) } })
    }

    private static func tag(from values: [String: Value]) throws -> Tag {
        var tag = Tag()
        for (key, value) in values {
            if key == "compilation" {
                guard let isCompilation = value.boolValue else { throw MCPToolError("compilation must be true or false.") }
                tag.isCompilation = isCompilation
                continue
            }
            guard let field = MCPTagField(rawValue: key) else { throw MCPToolError("Unknown tag: \(key)") }
            guard let text = value.stringValue ?? value.intValue.map(String.init) else {
                throw MCPToolError("\(key) must be a string. Use an empty string to remove the tag.")
            }
            tag[keyPath: field.keyPath] = text
        }
        guard tag.hasValidNumbersAllowingTokens else {
            throw MCPToolError("track, track_total, disc, disc_total and bpm must be whole numbers.")
        }
        return tag
    }

    func setArtwork(_ arguments: MCPArguments) async throws -> CallTool.Result {
        let ids = try arguments.requiredIDs("file_ids", limit: Self.maxItems)
        let imageID = try arguments.string("image_file_id")
        let removes = try arguments.bool("remove") ?? false
        let encodedImage = arguments.values["image_base64"].flatMap { $0.isNull ? nil : $0 }
        guard [imageID != nil, encodedImage != nil, removes].filter({ $0 }).count == 1 else {
            throw MCPToolError("Pass one of image_file_id, image_base64 or remove.")
        }
        var imageURL: URL?
        if let imageID {
            let file = try MCPLibrary.current.downloadedFile(for: imageID)
            guard file.type == .image else { throw MCPToolError("Not an image: \(imageID)") }
            imageURL = URL(filePath: file.path)
        }
        var tag = Tag()
        if !removes {
            tag.albumArt = try await inBackground { [imageURL] in
                try Self.image(at: imageURL, orEncoded: encodedImage?.stringValue)
            }
        }
        return try await write(ids.map { ($0, tag) }, removesArtwork: removes)
    }

    nonisolated private static func image(at url: URL?, orEncoded text: String?) throws -> Data {
        var data: Data?
        if let url {
            guard MCPLibrary.size(of: url) <= MCPLibrary.maxImageBytes else { throw MCPToolError("The image is too large.") }
            data = try Data(contentsOf: url)
        } else if let text {
            // Agents often pass a whole data: URL
            let encoded = text.hasPrefix("data:") ? text.drop { $0 != "," }.dropFirst() : text[...]
            data = Data(base64Encoded: String(encoded), options: .ignoreUnknownCharacters)
        }
        guard let data, imageSource(from: data) != nil, NSImage(data: data) != nil else {
            throw MCPToolError("The image couldn't be read, or is too large.")
        }
        return data
    }

    private func write(_ changes: [(id: String, tag: Tag)], removesArtwork: Bool = false) async throws -> CallTool.Result {
        let library = MCPLibrary.current
        var updated: [String] = []
        var paths = Set<String>()
        var failures: [(id: String, message: String)] = []
        for (id, tag) in changes where !Task.isCancelled {
            do {
                let file = try library.taggableFile(for: id)
                try checkCanChange(URL(filePath: file.path))
                guard await TagFileIO.save(tag, to: file, albumArtRemoved: removesArtwork) else {
                    throw MCPToolError("The tags couldn't be saved.")
                }
                if !updated.contains(id) {
                    updated.append(id)
                }
                paths.insert(file.path)
            } catch {
                failures.append((id, error.localizedDescription))
            }
        }
        if !paths.isEmpty {
            ThumbnailCache.shared.removeThumbnails(forPaths: paths)
            player.refreshMetadata(forPaths: paths)
            onLibraryChange?(paths)
        }
        return try Self.summary("updated", updated.map { .string($0) }, failures: failures)
    }
}
