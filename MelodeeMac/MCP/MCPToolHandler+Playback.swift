import Foundation
import MCP

enum MCPPlaybackAction: String, CaseIterable {
    case play, pause, stop
    case nextTrack = "next_track"
    case previousTrack = "previous_track"
}

enum MCPQueuePosition: String, CaseIterable {
    case next, last
}

enum MCPRepeatMode: String, CaseIterable {
    case off, one, all

    var repeatMode: RepeatMode {
        switch self {
        case .off: .none
        case .one: .single
        case .all: .all
        }
    }
}

extension MCPToolHandler {

    // MARK: - State

    func nowPlaying() throws -> CallTool.Result {
        var fields: [String: Value] = [
            "state": .string(player.currentFile == nil ? "stopped" : player.isPlaying ? "playing" : "paused"),
            "queue_count": .int(player.queue.count),
            "repeat_mode": .string(MCPRepeatMode.allCases.first { $0.repeatMode == player.repeatMode }?.rawValue ?? "off"),
            "level_volume": .bool(player.levelVolume.isOn)
        ]
        if let file = player.currentFile {
            var track = describeQueued(file, in: .current)
            track["title"] = player.metadata.map { .string($0.title) }
            track["artist"] = player.metadata?.artist.map { .string($0) }
            track["album"] = player.metadata?.album.map { .string($0) }
            fields["track"] = .object(track)
            fields["queue_index"] = player.currentIndex.map { .int($0) }
        }
        if let time = player.playbackTime {
            fields["position_seconds"] = .whole(time.currentTime)
            fields["duration_seconds"] = .whole(time.totalTime)
        }
        return try Self.success(.object(fields))
    }

    func queue(_ arguments: MCPArguments) throws -> CallTool.Result {
        let library = MCPLibrary.current
        let page = try arguments.page()
        let items = player.queue.enumerated().dropFirst(page.offset).prefix(page.limit).map { index, file -> Value in
            var item = describeQueued(file, in: library)
            item["index"] = .int(index)
            if index == player.currentIndex {
                item["is_current"] = true
            }
            return .object(item)
        }
        return try Self.success(["total": .int(player.queue.count), "offset": .int(page.offset), "items": .array(items)])
    }

    private func describeQueued(_ file: FSFile, in library: MCPLibrary) -> [String: Value] {
        let url = URL(filePath: file.path)
        var fields: [String: Value] = ["name": .string(url.lastPathComponent)]
        if library.contains(url) {
            fields["id"] = .string(library.id(for: url))
        }
        return fields
    }

    // MARK: - Queue

    func play(_ arguments: MCPArguments) async throws -> CallTool.Result {
        var files = try await files(from: arguments)
        if try arguments.bool("shuffle") ?? false {
            files.shuffle()
        }
        try Task.checkCancellation()
        player.play(files)
        return try nowPlaying()
    }

    func addToQueue(_ arguments: MCPArguments) async throws -> CallTool.Result {
        let position = try arguments.option("position", MCPQueuePosition.self) ?? .last
        let files = try await files(from: arguments)
        try Task.checkCancellation()
        switch position {
        case .next: player.playNext(files)
        case .last: player.playLast(files)
        }
        return try nowPlaying()
    }

    private func files(from arguments: MCPArguments) async throws -> [FSFile] {
        let library = MCPLibrary.current
        let ids = try arguments.ids("file_ids", limit: Self.maxItems)
        let folderID = try arguments.string("folder_id")
        switch (ids, folderID) {
        case (let ids?, nil):
            return try ids.map(library.playableFile(for:))
        case (nil, let folderID?):
            let folderURL = try library.folder(for: folderID)
            let files = try await inBackground {
                try library.entries(in: folderURL, recursive: true).compactMap(\.file).filter {
                    $0.isPlayableMedia() && MCPLibrary.isDownloaded(URL(filePath: $0.path))
                }
            }
            guard !files.isEmpty else { throw MCPToolError("No downloaded audio or video files in: \(folderID)") }
            return files
        default:
            throw MCPToolError("Pass either file_ids or folder_id.")
        }
    }

    func playQueueItem(_ arguments: MCPArguments) throws -> CallTool.Result {
        let index = try arguments.requiredInt("index")
        try checkQueueIndexes([index])
        player.play(at: index)
        return try nowPlaying()
    }

    func moveQueueItems(_ arguments: MCPArguments) throws -> CallTool.Result {
        let indexes = try queueIndexes(from: arguments)
        let destination = try arguments.requiredInt("before_index")
        guard (0...player.queue.count).contains(destination) else {
            throw MCPToolError("before_index must be between 0 and \(player.queue.count).")
        }
        player.moveQueueItems(at: indexes, to: destination)
        return try queue(MCPArguments(values: [:]))
    }

    func removeFromQueue(_ arguments: MCPArguments) throws -> CallTool.Result {
        let indexes = try queueIndexes(from: arguments)
        guard !indexes.contains(player.currentIndex ?? -1) else {
            throw MCPToolError("The current track can't be removed. Play another track or stop playback first.")
        }
        player.removeFromQueue(at: indexes)
        return try queue(MCPArguments(values: [:]))
    }

    private func queueIndexes(from arguments: MCPArguments) throws -> IndexSet {
        guard let indexes = try arguments.array("indexes", of: "integers", limit: Self.maxItems, \.intValue) else {
            throw MCPToolError("indexes is required.")
        }
        try checkQueueIndexes(indexes)
        return IndexSet(indexes)
    }

    private func checkQueueIndexes(_ indexes: [Int]) throws {
        guard indexes.allSatisfy(player.queue.indices.contains) else {
            throw MCPToolError("The queue has \(player.queue.count) items, numbered from 0.")
        }
    }

    // MARK: - Transport

    func controlPlayback(_ arguments: MCPArguments) throws -> CallTool.Result {
        guard let action = try arguments.option("action", MCPPlaybackAction.self) else {
            throw MCPToolError("action is required.")
        }
        guard player.currentFile != nil else { throw MCPToolError("Nothing is playing.") }
        switch action {
        case .play:
            if !player.isPlaying {
                player.resume()
            }
        case .pause: player.pause()
        case .stop: player.stop()
        case .nextTrack:
            guard player.canGoToNextTrack else { throw MCPToolError("This is the last track in the queue.") }
            player.skipToNextTrack()
        case .previousTrack: player.backToPreviousTrack()
        }
        return try nowPlaying()
    }

    func seek(_ arguments: MCPArguments) throws -> CallTool.Result {
        guard let time = player.playbackTime else { throw MCPToolError("Nothing is playing.") }
        guard player.supportsSeeking else { throw MCPToolError("This file doesn't support seeking.") }
        let target: Double
        switch (try arguments.number("position_seconds"), try arguments.number("offset_seconds")) {
        case (let position?, nil): target = position
        case (nil, let offset?): target = time.currentTime + offset
        default: throw MCPToolError("Pass either position_seconds or offset_seconds.")
        }
        guard target.isFinite, time.totalTime.isFinite, time.totalTime > 0 else {
            throw MCPToolError("This file doesn't support seeking.")
        }
        let position = min(max(0, target), time.totalTime)
        player.seek(to: position)
        var fields: [String: Value] = [:]
        fields["position_seconds"] = .whole(position)
        fields["duration_seconds"] = .whole(time.totalTime)
        return try Self.success(.object(fields))
    }

    func setPlaybackOptions(_ arguments: MCPArguments) throws -> CallTool.Result {
        let repeatMode = try arguments.option("repeat_mode", MCPRepeatMode.self)
        let levelVolume = try arguments.bool("level_volume")
        guard repeatMode != nil || levelVolume != nil else { throw MCPToolError("Pass repeat_mode or level_volume.") }
        if let repeatMode {
            player.repeatMode = repeatMode.repeatMode
        }
        if let levelVolume {
            player.levelVolume.isOn = levelVolume
        }
        return try nowPlaying()
    }
}
