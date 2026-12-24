import Foundation
import MCP

extension MCPToolHandler {

    func createFolder(_ arguments: MCPArguments) throws -> CallTool.Result {
        let library = MCPLibrary.current
        let parentURL = try library.folder(for: arguments.requiredString("parent_folder_id"))
        let url = parentURL.appending(path: try name(from: arguments), directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        onLibraryChange?([])
        return try Self.success(["id": .string(library.id(for: url))])
    }

    func renameItem(_ arguments: MCPArguments) async throws -> CallTool.Result {
        let library = MCPLibrary.current
        let url = try library.editableItem(for: arguments.requiredString("item_id"))
        var newName = try name(from: arguments)
        let isFolder = MCPLibrary.isFolder(url)
        let fileExtension = url.pathExtension
        if !isFolder, !fileExtension.isEmpty,
           URL(filePath: newName).pathExtension.caseInsensitiveCompare(fileExtension) != .orderedSame {
            newName += ".\(fileExtension)"
        }
        let newURL = url.deletingLastPathComponent().appending(path: newName)
        try checkCanChange(url)
        let oldPath = FilesystemManager.normalizedPath(url.path(percentEncoded: false))
        let newPath = newURL.path(percentEncoded: false)
        try await inBackground {
            try FileLock.withLock(url) {
                try Task.checkCancellation()
                try FileManager.default.moveItem(at: url, to: newURL)
                if !isFolder {
                    TrimBackups.moveBackup(from: oldPath, to: newPath)
                }
            }
        }
        player.updateQueuedPaths(afterMoving: [oldPath: newPath])
        onLibraryChange?([oldPath])
        return try Self.success(["id": .string(library.id(for: newURL))])
    }

    func moveItems(_ arguments: MCPArguments) async throws -> CallTool.Result {
        let library = MCPLibrary.current
        let folderURL = try library.folder(for: arguments.requiredString("folder_id"))
        let ids = try arguments.requiredIDs("item_ids", limit: Self.maxItems)
        var movedPaths: [String: String] = [:]
        var moved: [Value] = []
        var failures: [(id: String, message: String)] = []
        for id in ids where !Task.isCancelled {
            do {
                let url = try library.editableItem(for: id)
                try checkCanChange(url)
                let newPaths = try await inBackground {
                    let result = FilesystemManager.move([url], into: folderURL)
                    if let error = result.failures.first { throw error }
                    return result.movedPaths
                }
                guard let newPath = newPaths.values.first else {
                    throw MCPToolError("Already in the folder, or contains it.")
                }
                movedPaths.merge(newPaths) { $1 }
                moved.append(["old_id": .string(id), "id": .string(library.id(for: URL(filePath: newPath)))])
            } catch {
                failures.append((id, error.localizedDescription))
            }
        }
        player.updateQueuedPaths(afterMoving: movedPaths)
        onLibraryChange?(Set(movedPaths.keys))
        return try Self.summary("moved", moved, failures: failures)
    }

    func trashItems(_ arguments: MCPArguments) async throws -> CallTool.Result {
        let library = MCPLibrary.current
        var trashed: [Value] = []
        var paths = Set<String>()
        var failures: [(id: String, message: String)] = []
        for id in try arguments.requiredIDs("item_ids", limit: Self.maxItems) where !Task.isCancelled {
            do {
                let url = try library.editableItem(for: id)
                try checkCanChange(url)
                try await inBackground {
                    try FileLock.withLock(url) {
                        try Task.checkCancellation()
                        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                        let backupURL = TrimBackups.backupURL(for: url)
                        if FileManager.default.fileExists(atPath: backupURL.path(percentEncoded: false)) {
                            try? FileManager.default.trashItem(at: backupURL, resultingItemURL: nil)
                        }
                    }
                }
                trashed.append(.string(id))
                paths.insert(url.path(percentEncoded: false))
            } catch {
                failures.append((id, error.localizedDescription))
            }
        }
        onLibraryChange?(paths)
        return try Self.summary("trashed", trashed, failures: failures)
    }

    private func name(from arguments: MCPArguments) throws -> String {
        let name = try arguments.requiredString("name").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !name.hasPrefix("."), !name.contains("/"), !name.contains(":"), !name.contains("\0") else {
            throw MCPToolError("name can't be empty, start with a dot, or contain /, : or a null character.")
        }
        return name
    }
}
