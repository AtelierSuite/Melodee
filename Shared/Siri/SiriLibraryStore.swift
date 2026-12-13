import AppIntents
import CoreSpotlight
import Foundation
import SFBAudioEngine

/// Stable identifier encoding and Spotlight indexing for Melodee's library files, folders, and playlists.
@MainActor
final class SiriLibraryStore: Sendable {

    static let shared = SiriLibraryStore()

    private(set) var fileManager: FilesystemManager?
    private(set) var externalFolders: ExternalFoldersManager?
    private var indexTask: Task<Void, Never>?

    private init() {}

    func configure(fileManager: FilesystemManager, externalFolders: ExternalFoldersManager) {
        self.fileManager = fileManager
        self.externalFolders = externalFolders
    }

    // MARK: - Library Roots

    struct LibraryRoot: Sendable {
        let prefix: String
        let locationLabel: String
        let url: URL
    }

    func libraryRoots() -> [LibraryRoot] {
        var roots: [LibraryRoot] = []
        if let docs = fileManager?.documentsDirectoryURL {
            roots.append(LibraryRoot(prefix: "documents:", locationLabel: "On This Device", url: docs))
        }
        if let cloud = fileManager?.cloudDocumentsDirectoryURL {
            roots.append(LibraryRoot(prefix: "cloud:", locationLabel: "iCloud Drive", url: cloud))
        }
        if let external = externalFolders {
            for bookmark in external.bookmarks {
                if let url = external.resolveBookmark(bookmark) {
                    roots.append(LibraryRoot(
                        prefix: "external:\(bookmark.id.uuidString):",
                        locationLabel: bookmark.name,
                        url: url
                    ))
                }
            }
        }
        return roots
    }

    // MARK: - Stable Identifiers

    func stableID(forPath path: String) -> String {
        let normalized = FilesystemManager.normalizedPath(path)
        for root in libraryRoots() {
            let rootPath = FilesystemManager.normalizedPath(root.url.path(percentEncoded: false))
            if normalized == rootPath {
                return root.prefix
            }
            let rootWithSlash = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
            if normalized.hasPrefix(rootWithSlash) {
                let relative = String(normalized.dropFirst(rootWithSlash.count))
                return root.prefix + relative
            }
        }
        return "path:" + normalized
    }

    func locationLabel(forPath path: String) -> String {
        let normalized = FilesystemManager.normalizedPath(path)
        for root in libraryRoots() {
            let rootPath = FilesystemManager.normalizedPath(root.url.path(percentEncoded: false))
            let rootWithSlash = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
            if normalized == rootPath || normalized.hasPrefix(rootWithSlash) {
                return root.locationLabel
            }
        }
        return "External"
    }

    func url(forStableID id: String) -> URL? {
        if id.hasPrefix("documents:") {
            guard let docs = fileManager?.documentsDirectoryURL else { return nil }
            let relative = String(id.dropFirst("documents:".count))
            return relative.isEmpty ? docs : docs.appending(path: relative)
        }
        if id.hasPrefix("cloud:") {
            guard let cloud = fileManager?.cloudDocumentsDirectoryURL else { return nil }
            let relative = String(id.dropFirst("cloud:".count))
            return relative.isEmpty ? cloud : cloud.appending(path: relative)
        }
        if id.hasPrefix("external:") {
            let remainder = String(id.dropFirst("external:".count))
            guard let colonIndex = remainder.firstIndex(of: ":") else { return nil }
            let uuidString = String(remainder[..<colonIndex])
            let relative = String(remainder[remainder.index(after: colonIndex)...])
            guard let uuid = UUID(uuidString: uuidString),
                  let bookmark = externalFolders?.bookmark(with: uuid),
                  let rootURL = externalFolders?.resolveBookmark(bookmark) else { return nil }
            return relative.isEmpty ? rootURL : rootURL.appending(path: relative)
        }
        if id.hasPrefix("path:") {
            let absolute = String(id.dropFirst("path:".count))
            return URL(filePath: absolute)
        }
        return nil
    }

    func fsFile(forStableID id: String) -> FSFile? {
        guard let url = url(forStableID: id), let fileManager else { return nil }
        let resolvedURL = fileManager.fileURL(for: url)
        guard FileManager.default.fileExists(atPath: resolvedURL.path(percentEncoded: false)) || FSFile.isEvicted(atPath: resolvedURL.path(percentEncoded: false)) else {
            return nil
        }
        guard let type = fileManager.fileType(for: resolvedURL) else { return nil }
        return FSFile(
            name: resolvedURL.deletingPathExtension().lastPathComponent,
            extension: resolvedURL.pathExtension.lowercased(),
            path: resolvedURL.path(percentEncoded: false),
            type: type
        )
    }

    // MARK: - Entity Builders

    @available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
    func mediaEntity(for file: FSFile) -> MediaFileEntity? {
        guard file.isPlayableMedia() else { return nil }
        let evicted = file.isEvicted()
        let audio = (!evicted && file.type == .audio) ? AudioFile.read(for: file) : nil
        let title = audio?.title?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? file.name
        let artist = audio?.artist?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        let album = audio?.albumTitle?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        let genre = audio?.genre?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        return MediaFileEntity(
            id: stableID(forPath: file.path),
            title: title,
            fileName: file.name,
            artist: artist,
            album: album,
            genre: genre,
            folderName: file.containingFolderName(),
            mediaKind: file.type == .video ? .video : .audio,
            isDownloaded: !evicted
        )
    }

    @available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
    func folderEntity(forURL folderURL: URL) -> LibraryFolderEntity? {
        guard let fileManager else { return nil }
        let path = folderURL.path(percentEncoded: false)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
            return nil
        }
        let mediaCount = fileManager.playableFiles(in: folderURL).count
        let displayName = folderDisplayName(for: folderURL)
        return LibraryFolderEntity(
            id: stableID(forPath: path),
            name: displayName,
            location: locationLabel(forPath: path),
            trackCount: mediaCount
        )
    }

    func folderDisplayName(for folderURL: URL) -> String {
        let normalized = FilesystemManager.normalizedPath(folderURL.path(percentEncoded: false))
        for root in libraryRoots() {
            let rootPath = FilesystemManager.normalizedPath(root.url.path(percentEncoded: false))
            if normalized == rootPath {
                return root.locationLabel
            }
        }
        return folderURL.lastPathComponent
    }

    // MARK: - Library Enumeration

    @available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
    func allMediaEntities() -> [MediaFileEntity] {
        guard let fileManager else { return [] }
        var seen = Set<String>()
        var entities: [MediaFileEntity] = []
        for root in libraryRoots() {
            for file in fileManager.playableFiles(in: root.url) {
                let id = stableID(forPath: file.path)
                guard seen.insert(id).inserted, let entity = mediaEntity(for: file) else { continue }
                entities.append(entity)
            }
        }
        return entities
    }

    @available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
    func allFolderEntities() -> [LibraryFolderEntity] {
        guard let fileManager else { return [] }
        var seen = Set<String>()
        var results: [LibraryFolderEntity] = []

        func collect(_ url: URL) {
            let path = url.path(percentEncoded: false)
            let id = stableID(forPath: path)
            guard seen.insert(id).inserted else { return }
            let children = fileManager.files(in: url, recursive: false)
            let mediaCount = fileManager.playableFiles(in: url).count
            if mediaCount > 0 {
                results.append(LibraryFolderEntity(
                    id: id,
                    name: folderDisplayName(for: url),
                    location: locationLabel(forPath: path),
                    trackCount: mediaCount
                ))
            }
            for child in children {
                if let dir = child as? FSDirectory {
                    collect(URL(filePath: dir.path))
                }
            }
        }

        for root in libraryRoots() {
            collect(root.url)
        }
        return results
    }

    // MARK: - Spotlight Indexing

    func scheduleReindex() {
        guard #available(iOS 27.3, macOS 27.3, visionOS 27.3, *) else { return }
        indexTask?.cancel()
        indexTask = Task(priority: .utility) { [weak self] in
            guard let self else { return }
            await self.reindexAll()
        }
    }

    @available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
    func reindexAll() async {
        let media = allMediaEntities()
        let folders = allFolderEntities()
        let index = CSSearchableIndex.default()
        do {
            try await index.indexAppEntities(media)
            try await index.indexAppEntities(folders)
        } catch {
            debugPrint("Siri Spotlight indexing failed: \(error.localizedDescription)")
        }
        await reindexPlatformEntities()
    }

    @available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
    func reindexMediaFile(_ file: FSFile) async {
        guard let entity = mediaEntity(for: file) else { return }
        try? await CSSearchableIndex.default().indexAppEntities([entity])
    }

    var onReindexPlatformEntities: (@MainActor () async -> Void)?

    private func reindexPlatformEntities() async {
        await onReindexPlatformEntities?()
    }
}

private extension String {
    var nonEmpty: String? {
        isEmpty ? nil : self
    }
}
