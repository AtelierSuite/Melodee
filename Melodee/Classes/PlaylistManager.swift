import Foundation

enum PlaylistManager {

    static let playlistExtension = "mpl"

    // MARK: - Load / Save

    static func load(from url: URL) -> Playlist? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Playlist.self, from: data)
    }

    static func save(_ playlist: Playlist, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(playlist).write(to: url, options: .atomic)
    }

    // MARK: - Create

    /// Saves a new playlist, adding a number to its name if the folder already has one by that name.
    static func create(name: String, in directoryURL: URL, audioFiles: [FSFile]) throws -> URL {
        let name = availableName(name, in: directoryURL)
        let fileURL = fileURL(forName: name, in: directoryURL)

        let playlistFiles = audioFiles.compactMap { file -> PlaylistFile? in
            guard let relativePath = relativePath(
                from: directoryURL,
                to: URL(fileURLWithPath: file.path)
            ) else { return nil }
            return PlaylistFile(relativePath: relativePath)
        }
        let playlist = Playlist(name: name, files: playlistFiles)
        try save(playlist, to: fileURL)
        return fileURL
    }

    private static func fileURL(forName name: String, in directoryURL: URL) -> URL {
        directoryURL
            .appendingPathComponent(name.replacingOccurrences(of: "/", with: "-"))
            .appendingPathExtension(playlistExtension)
    }

    private static func availableName(_ name: String, in directoryURL: URL) -> String {
        func exists(_ candidate: String) -> Bool {
            let path = fileURL(forName: candidate, in: directoryURL).path(percentEncoded: false)
            return FileManager.default.fileExists(atPath: path) || FSFile.isEvicted(atPath: path)
        }
        guard exists(name) else { return name }
        var number = 2
        while exists("\(name) \(number)") {
            number += 1
        }
        return "\(name) \(number)"
    }

    /// Computes a relative path from a directory to a file.
    static func relativePath(from base: URL, to target: URL) -> String? {
        let basePath = base.standardizedFileURL.path(percentEncoded: false)
        let targetPath = target.standardizedFileURL.path(percentEncoded: false)

        let baseComponents = basePath.split(separator: "/", omittingEmptySubsequences: true)
        let targetComponents = targetPath.split(separator: "/", omittingEmptySubsequences: true)

        var commonLength = 0
        while commonLength < baseComponents.count && commonLength < targetComponents.count
                && baseComponents[commonLength] == targetComponents[commonLength] {
            commonLength += 1
        }

        // Number of ".." needed to go up from base
        let ups = baseComponents.count - commonLength
        var parts: [String] = Array(repeating: "..", count: ups)
        parts.append(contentsOf: targetComponents[commonLength...].map(String.init))

        let result = parts.joined(separator: "/")
        return result.isEmpty ? nil : result
    }

    // MARK: - Helpers

    static func directoryURL(for playlistFileURL: URL) -> URL {
        playlistFileURL.deletingLastPathComponent()
    }

    static func isPlaylistFile(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == playlistExtension
    }
}
