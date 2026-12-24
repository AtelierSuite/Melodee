import AppKit
import Foundation
import ImageIO
import MCP
import Prelude
import SFBAudioEngine
import Videoglot

enum MCPSearchType: String, CaseIterable {
    case folder, audio, video, image, text, pdf, zip, playlist
}

extension MCPToolHandler {

    func listLocations() throws -> CallTool.Result {
        let library = MCPLibrary.current
        let locations = library.roots.map { root -> Value in
            let name = switch root.prefix {
            case "documents:": LibraryLocation.local.title
            case "cloud:": LibraryLocation.cloud.title
            default: root.locationLabel
            }
            return ["id": .string(root.prefix), "name": .string(name)]
        }
        return try Self.success(["locations": .array(locations)])
    }

    func listFolder(_ arguments: MCPArguments) async throws -> CallTool.Result {
        let library = MCPLibrary.current
        let folderURL = try library.folder(for: arguments.requiredString("folder_id"))
        let page = try arguments.page()
        let items = try await inBackground { try library.entries(in: folderURL).compactMap(\.item) }
        return try Self.success(Self.describe(items, page: page, in: library))
    }

    func searchLibrary(_ arguments: MCPArguments) async throws -> CallTool.Result {
        let library = MCPLibrary.current
        let query = try arguments.requiredString("query").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { throw MCPToolError("query is empty.") }
        let type = try arguments.option("type", MCPSearchType.self)
        let matchesTags = try arguments.bool("match_tags") ?? false
        let page = try arguments.page()
        let folderURLs = try arguments.string("folder_id").map { [try library.folder(for: $0)] } ?? library.roots.map(\.url)

        let items = try await inBackground {
            var seenPaths = Set<String>()
            var items: [BrowserItem] = []
            for folderURL in folderURLs {
                let entries = (try? library.entries(in: folderURL, recursive: true)) ?? []
                for entry in entries
                where type == nil || type?.rawValue == entry.file?.type.rawValue ?? "folder" {
                    try Task.checkCancellation()
                    guard entry.url.lastPathComponent.localizedCaseInsensitiveContains(query)
                            || matchesTags && Self.hasTags(matching: query, in: entry),
                          seenPaths.insert(FilesystemManager.normalizedPath(entry.url.path(percentEncoded: false))).inserted,
                          let item = entry.item else { continue }
                    items.append(item)
                }
            }
            try Task.checkCancellation()
            return items.sorted(by: BrowserItem.isOrderedBefore)
        }
        return try Self.success(Self.describe(items, page: page, in: library))
    }

    /// Whether an audio file's title, artist, album, album artist, genre or composer contains the query.
    nonisolated private static func hasTags(matching query: String, in entry: MCPLibrary.Entry) -> Bool {
        guard let file = entry.file, file.isTaggableAudio(), MCPLibrary.isDownloaded(entry.url),
              let audio = AudioFile.read(for: file) else { return false }
        return [audio.title, audio.artist, audio.albumTitle, audio.albumArtist, audio.genre, audio.composer]
            .contains { $0?.localizedCaseInsensitiveContains(query) ?? false }
    }

    private static func describe(_ items: [BrowserItem], page: (offset: Int, limit: Int), in library: MCPLibrary) -> Value {
        [
            "total": .int(items.count),
            "offset": .int(page.offset),
            "items": .array(items.dropFirst(page.offset).prefix(page.limit).map(library.description(of:)))
        ]
    }

    // MARK: - Tracks

    func trackInfo(_ arguments: MCPArguments) async throws -> CallTool.Result {
        let library = MCPLibrary.current
        let ids = try arguments.requiredIDs("file_ids", limit: 50)
        let (tracks, failures) = try await inBackground {
            var tracks: [Value] = []
            var failures: [(id: String, message: String)] = []
            for id in ids {
                try Task.checkCancellation()
                do {
                    tracks.append(Self.describeTrack(try library.playableFile(for: id), id: id))
                } catch {
                    failures.append((id, error.localizedDescription))
                }
            }
            return (tracks, failures)
        }
        return try Self.summary("tracks", tracks, failures: failures)
    }

    nonisolated static func describeTrack(_ file: FSFile, id: String) -> Value {
        var fields: [String: Value] = [
            "id": .string(id),
            "file_name": .string(URL(filePath: file.path).lastPathComponent),
            "type": .string(file.type.rawValue),
            "can_edit_tags": .bool(file.isTaggableAudio())
        ]
        if file.type == .audio, let properties = AudioFile.read(for: file)?.properties {
            fields["duration_seconds"] = properties.duration.flatMap(Value.decimal)
            fields["sample_rate"] = properties.sampleRate.flatMap(Value.whole)
            fields["channels"] = properties.channelCount.map { .int(Int($0)) }
            fields["bit_depth"] = properties.bitDepth.map { .int($0) }
            fields["bitrate_kbps"] = properties.bitrate.flatMap(Value.whole)
        }
        if file.isTaggableAudio(), let snapshot = TagSnapshot.read(paths: [file.path]) {
            let tag = Tag(from: snapshot)
            var tags: [String: Value] = [:]
            for field in MCPTagField.allCases where field != .lyrics {
                if let value = tag[keyPath: field.keyPath], !value.isEmpty {
                    tags[field.rawValue] = .string(value)
                }
            }
            if tag.isCompilation == true {
                tags["compilation"] = true
            }
            fields["tags"] = .object(tags)
            fields["has_artwork"] = .bool(tag.albumArt != nil)
            fields["has_embedded_lyrics"] = .bool(!(tag.lyrics ?? "").isEmpty)
        }
        return .object(fields)
    }

    func artwork(_ arguments: MCPArguments) async throws -> CallTool.Result {
        let id = try arguments.requiredString("file_id")
        let file = try MCPLibrary.current.downloadedFile(for: id)
        let size = min(max(64, try arguments.int("max_dimension") ?? 512), 2048)
        let url = URL(filePath: file.path)
        if file.type == .image, MCPLibrary.size(of: url) > MCPLibrary.maxImageBytes {
            throw MCPToolError("The image is too large: \(id)")
        }
        let image = try await inBackground { () -> Data? in
            let data = file.type == .image ? try Data(contentsOf: url) : AudioFile.read(for: file)?.coverArtData
            return data.flatMap { Self.jpegData(from: $0, maxDimension: size) }
        }
        guard let image else { throw MCPToolError("No artwork in: \(id)") }
        return .image(image, mimeType: "image/jpeg")
    }

    /// The image, if it can be read and decoding it wouldn't take up most of the memory.
    nonisolated static func imageSource(from data: Data) -> CGImageSource? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Double,
              let height = properties[kCGImagePropertyPixelHeight] as? Double,
              width * height <= 100_000_000 else { return nil }
        return source
    }

    nonisolated private static func jpegData(from data: Data, maxDimension: Int) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxDimension
        ]
        guard let source = imageSource(from: data),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    }

    func lyrics(_ arguments: MCPArguments) async throws -> CallTool.Result {
        let id = try arguments.requiredString("file_id")
        let library = MCPLibrary.current
        let url = URL(filePath: try library.playableFile(for: id).path)
        let sidecar = try await inBackground { () -> String? in
            let sidecarURL = url.deletingPathExtension().appendingPathExtension("lrc")
            guard library.contains(sidecarURL), MCPLibrary.isRegularFile(sidecarURL), MCPLibrary.isDownloaded(sidecarURL),
                  MCPLibrary.size(of: sidecarURL) <= MCPLibrary.maxLyricsBytes else { return nil }
            return TimedTextCodec.lyricsSidecar(for: url).map { TimedTextCodec.serialize($0, as: .lrc) }
        }
        if let sidecar {
            return try Self.success(["source": "lrc_file", "lyrics": .string(sidecar)])
        }
        guard let embedded = await EmbeddedLyrics.read(from: url) else { throw MCPToolError("No lyrics in: \(id)") }
        return try Self.success(["source": "embedded", "lyrics": .string(embedded)])
    }
}
