import AppIntents
import CoreSpotlight
import Foundation
import SFBAudioEngine

/// Stable identifier encoding and Spotlight indexing for Melodee's library files, folders, and playlists.
@MainActor
final class SiriLibraryStore {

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
                if let url = external.resolvedURLs[bookmark.id] ?? external.resolveBookmark(bookmark) {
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
        Self.stableID(forPath: path, roots: libraryRoots())
    }

    nonisolated static func stableID(forPath path: String, roots: [LibraryRoot]) -> String {
        let normalized = FilesystemManager.normalizedPath(path)
        for root in roots {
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
        Self.locationLabel(forPath: path, roots: libraryRoots())
    }

    nonisolated static func locationLabel(forPath path: String, roots: [LibraryRoot]) -> String {
        let normalized = FilesystemManager.normalizedPath(path)
        for root in roots {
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
                  let rootURL = externalFolders?.resolvedURLs[uuid] ?? externalFolders?.resolveBookmark(bookmark) else { return nil }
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
        Self.mediaEntity(for: file, roots: libraryRoots())
    }

    @available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
    nonisolated static func mediaEntity(for file: FSFile, roots: [LibraryRoot]) -> MediaFileEntity? {
        guard file.isPlayableMedia() else { return nil }
        let evicted = file.isEvicted()
        let audio = (!evicted && file.type == .audio) ? AudioFile.read(for: file) : nil
        let title = audio?.title?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? file.name
        let artist = audio?.artist?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        let album = audio?.albumTitle?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        let genre = audio?.genre?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        return MediaFileEntity(
            id: stableID(forPath: file.path, roots: roots),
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
        let roots = libraryRoots()
        let mediaCount = fileManager.playableFiles(in: folderURL).count
        let displayName = Self.folderDisplayName(for: folderURL, roots: roots)
        return LibraryFolderEntity(
            id: Self.stableID(forPath: path, roots: roots),
            name: displayName,
            location: Self.locationLabel(forPath: path, roots: roots),
            trackCount: mediaCount
        )
    }

    func folderDisplayName(for folderURL: URL) -> String {
        Self.folderDisplayName(for: folderURL, roots: libraryRoots())
    }

    nonisolated static func folderDisplayName(for folderURL: URL, roots: [LibraryRoot]) -> String {
        let normalized = FilesystemManager.normalizedPath(folderURL.path(percentEncoded: false))
        for root in roots {
            let rootPath = FilesystemManager.normalizedPath(root.url.path(percentEncoded: false))
            if normalized == rootPath {
                return root.locationLabel
            }
        }
        return folderURL.lastPathComponent
    }

    // MARK: - Spotlight Indexing

    func scheduleReindex() {
        guard #available(iOS 27.3, macOS 27.3, visionOS 27.3, *) else { return }
        indexTask?.cancel()
        let roots = libraryRoots()
        let reindexPlatform = onReindexPlatformEntities
        indexTask = Task.detached(priority: .utility) {
            await Self.reindexAll(roots: roots, reindexPlatform: reindexPlatform)
        }
    }

    @available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
    nonisolated static func reindexAll(
        roots: [LibraryRoot],
        reindexPlatform: (@Sendable ([LibraryRoot]) async -> Void)?
    ) async {
        let (media, folders) = scanLibrary(roots: roots, includeMedia: true)
        guard !Task.isCancelled else { return }
        let index = CSSearchableIndex.default()
        do {
            try await index.indexAppEntities(media)
            try await index.indexAppEntities(folders)
        } catch {
            debugPrint("Siri Spotlight indexing failed: \(error.localizedDescription)")
        }
        guard !Task.isCancelled else { return }
        await reindexPlatform?(roots)
    }

    @available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
    func reindexMediaFile(_ file: FSFile) async {
        let roots = libraryRoots()
        let entity = await Task.detached(priority: .utility) {
            Self.mediaEntity(for: file, roots: roots)
        }.value
        guard let entity else { return }
        try? await CSSearchableIndex.default().indexAppEntities([entity])
    }

    var onReindexPlatformEntities: (@Sendable ([LibraryRoot]) async -> Void)?
}

extension SiriLibraryStore {

    @available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
    nonisolated static func scanLibrary(
        roots: [LibraryRoot],
        includeMedia: Bool = true
    ) -> (media: [MediaFileEntity], folders: [LibraryFolderEntity]) {
        var state = LibraryScanState(roots: roots, includeMedia: includeMedia)
        for root in roots where !Task.isCancelled {
            _ = state.walk(root.url, isRoot: true)
        }
        return (state.mediaEntities, state.folderEntities)
    }

    nonisolated static func unwrappedICloudURL(for url: URL) -> URL {
        var fileName = url.lastPathComponent
        if fileName.hasPrefix(".") && fileName.hasSuffix(".icloud") {
            let fromIndex = fileName.index(fileName.startIndex, offsetBy: 1)
            let toIndex = fileName.index(fileName.endIndex, offsetBy: -7)
            fileName = String(fileName[fromIndex..<toIndex])
            return url.deletingLastPathComponent().appending(path: fileName)
        }
        return url
    }
}

@available(iOS 27.3, macOS 27.3, visionOS 27.3, *)
private struct LibraryScanState {
    let roots: [SiriLibraryStore.LibraryRoot]
    let includeMedia: Bool
    var seenMedia = Set<String>()
    var seenFolders = Set<String>()
    var mediaEntities: [MediaFileEntity] = []
    var folderEntities: [LibraryFolderEntity] = []

    mutating func walk(_ directoryURL: URL, isRoot: Bool) -> Int {
        guard !Task.isCancelled else { return 0 }
        let path = directoryURL.path(percentEncoded: false)
        let folderID = SiriLibraryStore.stableID(forPath: path, roots: roots)
        guard seenFolders.insert(folderID).inserted else { return 0 }
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: []
        ) else { return 0 }

        var trackCount = 0
        var subdirectories: [URL] = []

        for url in contents {
            guard !Task.isCancelled else { return trackCount }
            if (isRoot && url.hasDirectoryPath && url.lastPathComponent == ".Trash") || TrimBackups.isBackup(url) {
                continue
            }
            if url.hasDirectoryPath {
                subdirectories.append(url)
            } else if recordPlayableFile(at: url) {
                trackCount += 1
            }
        }

        for subdir in subdirectories {
            trackCount += walk(subdir, isRoot: false)
        }

        if trackCount > 0 {
            folderEntities.append(LibraryFolderEntity(
                id: folderID,
                name: SiriLibraryStore.folderDisplayName(for: directoryURL, roots: roots),
                location: SiriLibraryStore.locationLabel(forPath: path, roots: roots),
                trackCount: trackCount
            ))
        }
        return trackCount
    }

    private mutating func recordPlayableFile(at url: URL) -> Bool {
        let resolvedURL = SiriLibraryStore.unwrappedICloudURL(for: url)
        let ext = resolvedURL.pathExtension.lowercased()
        let fileType = FilesystemManager.fileType(forExtension: ext)
        guard fileType == .audio || fileType == .video else { return false }
        guard includeMedia else { return true }

        let filePath = resolvedURL.path(percentEncoded: false)
        let fileID = SiriLibraryStore.stableID(forPath: filePath, roots: roots)
        guard seenMedia.insert(fileID).inserted else { return true }

        let file = FSFile(
            name: resolvedURL.deletingPathExtension().lastPathComponent,
            extension: ext,
            path: filePath,
            type: fileType
        )
        if let entity = SiriLibraryStore.mediaEntity(for: file, roots: roots) {
            mediaEntities.append(entity)
        }
        return true
    }
}

private extension String {
    var nonEmpty: String? {
        isEmpty ? nil : self
    }
}
