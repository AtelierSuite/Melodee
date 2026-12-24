import Foundation
import MCP

/// Turns item IDs into files inside the library, refusing anything hidden or outside the sidebar's folders.
struct MCPLibrary: Sendable {

    struct Entry: Sendable {
        let url: URL
        /// Nil for a folder.
        let file: FSFile?

        var item: BrowserItem? {
            if let file {
                return BrowserItem.item(for: file)
            }
            return BrowserItem.item(for: FSDirectory(
                name: url.lastPathComponent, path: url.path(percentEncoded: false), files: []
            ))
        }
    }

    static let maxImageBytes = 24 * 1024 * 1024
    static let maxLyricsBytes = 4 * 1024 * 1024

    let roots: [SiriLibraryStore.LibraryRoot]
    private let resolvedRoots: [[String]]

    @MainActor
    static var current: MCPLibrary {
        MCPLibrary(roots: SiriLibraryStore.shared.libraryRoots())
    }

    init(roots: [SiriLibraryStore.LibraryRoot]) {
        let available = roots.filter { Self.isFolder($0.url) }
        self.roots = available
        resolvedRoots = available.compactMap { Self.resolve($0.url)?.pathComponents }
    }

    func id(for url: URL) -> String {
        SiriLibraryStore.stableID(forPath: url.path(percentEncoded: false), roots: roots)
    }

    func url(for id: String) throws -> URL {
        guard let root = roots.first(where: { id.hasPrefix($0.prefix) }) else { throw MCPToolError.itemNotFound(id) }
        let relativePath = String(id.dropFirst(root.prefix.count))
        guard !relativePath.isEmpty else { return root.url }
        guard !relativePath.contains("\0"), !relativePath.split(separator: "/").contains(where: { $0.hasPrefix(".") }) else {
            throw MCPToolError.itemNotFound(id)
        }
        let url = root.url.appending(path: relativePath)
        guard contains(url) else { throw MCPToolError.itemNotFound(id) }
        return url
    }

    /// Whether the item exists and is in the library once every link is followed, with nothing hidden on the way.
    func contains(_ url: URL) -> Bool {
        guard let resolved = Self.resolve(url) else { return false }
        let components = resolved.pathComponents
        return resolvedRoots.contains { root in
            guard components.starts(with: root) else { return false }
            var folder = URL(filePath: "/" + root.dropFirst().joined(separator: "/"))
            return components.dropFirst(root.count).allSatisfy { component in
                folder.append(path: component)
                return !component.hasPrefix(".") && !Self.isHidden(folder)
            }
        }
    }

    /// Lists a folder, or everything below it, in the browser's order. Linked folders are listed but not entered.
    func entries(in folderURL: URL, recursive: Bool = false) throws -> [Entry] {
        try Task.checkCancellation()
        let contents = try FileManager.default.contentsOfDirectory(
            at: folderURL, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isHiddenKey]
        )
        let entries = contents.compactMap { url -> (entry: Entry, isLink: Bool)? in
            var name = url.lastPathComponent
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                name = String(name.dropFirst().dropLast(".icloud".count))
            }
            guard !name.hasPrefix(".") else { return nil }
            let url = folderURL.appending(path: name)
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isHiddenKey])
            let isLink = values?.isSymbolicLink ?? false
            guard values?.isHidden != true, !isLink || contains(url) else { return nil }
            if isLink ? Self.isFolder(url) : values?.isDirectory ?? false {
                return (Entry(url: url, file: nil), isLink)
            }
            // Reading a pipe would wait forever
            guard Self.isRegularFile(url) || FSFile.isEvicted(atPath: url.path(percentEncoded: false)) else { return nil }
            return FilesystemManager.file(at: url).map { (Entry(url: url, file: $0), isLink) }
        }.sorted { lhs, rhs in
            if (lhs.entry.file == nil) != (rhs.entry.file == nil) {
                return lhs.entry.file == nil
            }
            return lhs.entry.url.lastPathComponent.localizedStandardCompare(rhs.entry.url.lastPathComponent) == .orderedAscending
        }
        guard recursive else { return entries.map(\.entry) }
        return try entries.flatMap { entry, isLink in
            try Task.checkCancellation()
            guard entry.file == nil, !isLink else { return [entry] }
            do {
                return [entry] + (try self.entries(in: entry.url, recursive: true))
            } catch let error as CancellationError {
                throw error
            } catch {
                return [entry]
            }
        }
    }

    func folder(for id: String) throws -> URL {
        let url = try url(for: id)
        guard Self.isFolder(url) else { throw MCPToolError("Not a folder: \(id)") }
        return url
    }

    func file(for id: String) throws -> FSFile {
        let url = try url(for: id)
        guard let file = FilesystemManager.file(at: url), file.isEvicted() || Self.isRegularFile(url) else {
            throw MCPToolError("Not a file Melodee can open: \(id)")
        }
        return file
    }

    func downloadedFile(for id: String) throws -> FSFile {
        let file = try file(for: id)
        guard Self.isDownloaded(URL(filePath: file.path)) else {
            throw MCPToolError("Stored in iCloud and not downloaded to this Mac: \(id)")
        }
        return file
    }

    func playableFile(for id: String) throws -> FSFile {
        let file = try downloadedFile(for: id)
        guard file.isPlayableMedia() else { throw MCPToolError("Not an audio or video file: \(id)") }
        return file
    }

    func taggableFile(for id: String) throws -> FSFile {
        let file = try downloadedFile(for: id)
        guard file.isTaggableAudio() else { throw MCPToolError("Tags can't be edited in this kind of file: \(id)") }
        return file
    }

    /// An item that can be renamed, moved or trashed, which the library's own folders can't be.
    func editableItem(for id: String) throws -> URL {
        let url = try url(for: id)
        let path = FilesystemManager.normalizedPath(url.path(percentEncoded: false))
        let isRoot = roots.contains { FilesystemManager.normalizedPath($0.url.path(percentEncoded: false)) == path }
        guard !isRoot else { throw MCPToolError("Library locations can't be changed: \(id)") }
        return url
    }

    func description(of item: BrowserItem) -> Value {
        var fields: [String: Value] = [
            "id": .string(id(for: item.url)),
            "name": .string(item.name),
            "type": .string(item.file?.type.rawValue ?? "folder")
        ]
        if let size = item.size {
            fields["size_bytes"] = .int(Int(size))
        }
        if let file = item.file, !Self.isDownloaded(URL(filePath: file.path)) {
            fields["is_downloaded"] = false
        }
        return .object(fields)
    }

    static func isFolder(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path(percentEncoded: false), isDirectory: &isDirectory)
            && isDirectory.boolValue
    }

    /// Whether all of the file is on this Mac, so reading it doesn't wait for iCloud or another cloud drive.
    static func isDownloaded(_ url: URL) -> Bool {
        var info = stat()
        guard stat(url.path(percentEncoded: false), &info) == 0 else { return false }
        return info.st_flags & UInt32(SF_DATALESS) == 0 && !FSFile.isEvicted(atPath: url.path(percentEncoded: false))
    }

    static func size(of url: URL) -> Int {
        var info = stat()
        return stat(url.path(percentEncoded: false), &info) == 0 ? Int(info.st_size) : 0
    }

    static func isRegularFile(_ url: URL) -> Bool {
        var info = stat()
        return stat(url.path(percentEncoded: false), &info) == 0 && info.st_mode & S_IFMT == S_IFREG
    }

    private static func isHidden(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isHiddenKey]))?.isHidden ?? false
    }

    /// The real location once every link is followed. Items evicted from iCloud may only have a placeholder.
    private static func resolve(_ url: URL) -> URL? {
        let path = url.path(percentEncoded: false)
        if let resolved = realpath(path, nil) {
            defer { free(resolved) }
            return URL(filePath: String(cString: resolved))
        }
        var info = stat()
        guard lstat(path, &info) != 0, FSFile.isEvicted(atPath: path),
              let folder = realpath(url.deletingLastPathComponent().path(percentEncoded: false), nil) else { return nil }
        defer { free(folder) }
        return URL(filePath: String(cString: folder)).appending(path: url.lastPathComponent)
    }
}

struct MCPToolError: LocalizedError {

    let errorDescription: String?

    init(_ message: String) {
        errorDescription = message
    }

    static func itemNotFound(_ id: String) -> MCPToolError {
        MCPToolError("No item in the library with ID: \(id)")
    }
}

extension Value {

    /// Leaves out numbers JSON can't hold, which damaged files and live streams can report.
    static func whole(_ number: Double) -> Value? {
        Int(exactly: number.rounded(.towardZero)).map { .int($0) }
    }

    static func decimal(_ number: Double) -> Value? {
        let rounded = (number * 10).rounded() / 10
        return rounded.isFinite ? .double(rounded) : nil
    }
}

/// Runs work off the main thread that is cancelled along with the call.
func inBackground<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
    let task = Task.detached(priority: .userInitiated, operation: work)
    return try await withTaskCancellationHandler {
        try await task.value
    } onCancel: {
        task.cancel()
    }
}

/// The arguments of a tool call, checked as they're read.
struct MCPArguments: Sendable {

    let values: [String: Value]

    private func value(_ key: String) -> Value? {
        values[key].flatMap { $0.isNull ? nil : $0 }
    }

    private func read<T>(_ key: String, as type: String, _ transform: (Value) -> T?) throws -> T? {
        guard let value = value(key) else { return nil }
        guard let result = transform(value) else { throw MCPToolError("\(key) must be \(type).") }
        return result
    }

    private func require<T>(_ key: String, _ value: T?) throws -> T {
        guard let value else { throw MCPToolError("\(key) is required.") }
        return value
    }

    func string(_ key: String) throws -> String? { try read(key, as: "a string", \.stringValue) }
    func bool(_ key: String) throws -> Bool? { try read(key, as: "true or false", \.boolValue) }
    func int(_ key: String) throws -> Int? { try read(key, as: "an integer", \.intValue) }

    func number(_ key: String) throws -> Double? {
        try read(key, as: "a number") { ($0.doubleValue ?? $0.intValue.map(Double.init)).flatMap { $0.isFinite ? $0 : nil } }
    }

    func requiredString(_ key: String) throws -> String { try require(key, string(key)) }
    func requiredInt(_ key: String) throws -> Int { try require(key, int(key)) }

    func option<T: RawRepresentable & CaseIterable>(_ key: String, _: T.Type) throws -> T? where T.RawValue == String {
        try read(key, as: "one of: " + T.allCases.map(\.rawValue).joined(separator: ", ")) {
            $0.stringValue.flatMap(T.init(rawValue:))
        }
    }

    func array<T>(_ key: String, of type: String, limit: Int, _ transform: (Value) -> T?) throws -> [T]? {
        let items = try read(key, as: "an array of \(type)") { value -> [T]? in
            guard let array = value.arrayValue else { return nil }
            let items = array.compactMap(transform)
            return items.count == array.count ? items : nil
        }
        guard let items else { return nil }
        guard !items.isEmpty else { throw MCPToolError("\(key) is empty.") }
        guard items.count <= limit else { throw MCPToolError("\(key) can have up to \(limit) items.") }
        return items
    }

    func ids(_ key: String, limit: Int) throws -> [String]? {
        try array(key, of: "IDs", limit: limit, \.stringValue)
    }

    func requiredIDs(_ key: String, limit: Int) throws -> [String] {
        try require(key, ids(key, limit: limit))
    }

    func page(defaultLimit: Int = 100, maximum: Int = 500) throws -> (offset: Int, limit: Int) {
        (max(0, try int("offset") ?? 0), min(max(1, try int("limit") ?? defaultLimit), maximum))
    }
}
