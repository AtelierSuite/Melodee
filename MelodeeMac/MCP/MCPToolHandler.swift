import Foundation
import MCP

/// Runs the tools that agents call.
@MainActor
final class MCPToolHandler {

    static let maxItems = 200

    /// Called after files changed, with the paths that were written, moved or removed.
    var onLibraryChange: ((Set<String>) -> Void)?

    /// Whether the user has edits in the app, to the file or to one inside the folder, that they haven't saved.
    var hasUnsavedEdits: (URL) -> Bool = { _ in false }

    private var lastChange: Task<CallTool.Result, Never>?

    var player: MacPlayer { MacServices.shared.player }

    func call(_ name: String, arguments: [String: Value]) async -> CallTool.Result {
        guard let tool = MCPToolName(rawValue: name) else {
            return Self.failure("Unknown tool: \(name)")
        }
        let arguments = MCPArguments(values: arguments)
        guard tool.changesFiles else {
            return await run(tool, arguments)
        }
        // Agents send calls in parallel, but a file must only be written by one of them at a time
        let previousChange = lastChange
        let change = Task {
            _ = await previousChange?.value
            return await run(tool, arguments)
        }
        lastChange = change
        return await withTaskCancellationHandler {
            await change.value
        } onCancel: {
            change.cancel()
        }
    }

    /// Checked right before each item is changed, since a long call can outlast the setting or the client.
    func checkCanChange(_ url: URL? = nil) throws {
        try Task.checkCancellation()
        guard !Preferences.isMCPServerReadOnly else {
            throw MCPToolError("Melodee is in Read-Only Mode. The user can turn it off in Melodee > Settings > MCP.")
        }
        if let url, hasUnsavedEdits(url) {
            throw MCPToolError("The user is editing this in Melodee. Ask them to save or cancel, then try again.")
        }
    }

    private func run(_ tool: MCPToolName, _ arguments: MCPArguments) async -> CallTool.Result {
        do {
            if tool.changesFiles {
                try checkCanChange()
            }
            switch tool {
            case .listLocations: return try listLocations()
            case .listFolder: return try await listFolder(arguments)
            case .searchLibrary: return try await searchLibrary(arguments)
            case .getTrackInfo: return try await trackInfo(arguments)
            case .getArtwork: return try await artwork(arguments)
            case .getLyrics: return try await lyrics(arguments)
            case .getNowPlaying: return try nowPlaying()
            case .getQueue: return try queue(arguments)
            case .play: return try await play(arguments)
            case .addToQueue: return try await addToQueue(arguments)
            case .controlPlayback: return try controlPlayback(arguments)
            case .seek: return try seek(arguments)
            case .playQueueItem: return try playQueueItem(arguments)
            case .moveQueueItems: return try moveQueueItems(arguments)
            case .removeFromQueue: return try removeFromQueue(arguments)
            case .setPlaybackOptions: return try setPlaybackOptions(arguments)
            case .updateTags: return try await updateTags(arguments)
            case .setArtwork: return try await setArtwork(arguments)
            case .createFolder: return try createFolder(arguments)
            case .renameItem: return try await renameItem(arguments)
            case .moveItems: return try await moveItems(arguments)
            case .trashItems: return try await trashItems(arguments)
            }
        } catch {
            return Self.failure(error.localizedDescription)
        }
    }

    // MARK: - Results

    static func success(_ value: Value) throws -> CallTool.Result {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return .text(String(decoding: try encoder.encode(value), as: UTF8.self))
    }

    static func failure(_ message: String) -> CallTool.Result {
        .error(message)
    }

    /// Lists what happened to each item, which is an error only when nothing worked.
    static func summary(_ key: String, _ succeeded: [Value], failures: [(id: String, message: String)]) throws -> CallTool.Result {
        var fields: [String: Value] = [key: .array(succeeded)]
        if !failures.isEmpty {
            fields["failed"] = .array(failures.map { ["id": .string($0.id), "error": .string($0.message)] })
        }
        return CallTool.Result(
            content: try success(.object(fields)).content,
            isError: succeeded.isEmpty && !failures.isEmpty
        )
    }
}
