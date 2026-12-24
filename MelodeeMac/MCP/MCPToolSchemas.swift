import MCP

enum MCPToolName: String {
    case listLocations = "list_locations"
    case listFolder = "list_folder"
    case searchLibrary = "search_library"
    case getTrackInfo = "get_track_info"
    case getArtwork = "get_artwork"
    case getLyrics = "get_lyrics"
    case getNowPlaying = "get_now_playing"
    case getQueue = "get_queue"
    case play
    case addToQueue = "add_to_queue"
    case controlPlayback = "control_playback"
    case seek
    case playQueueItem = "play_queue_item"
    case moveQueueItems = "move_queue_items"
    case removeFromQueue = "remove_from_queue"
    case setPlaybackOptions = "set_playback_options"
    case updateTags = "update_tags"
    case setArtwork = "set_artwork"
    case createFolder = "create_folder"
    case renameItem = "rename_item"
    case moveItems = "move_items"
    case trashItems = "trash_items"

    var changesFiles: Bool {
        switch self {
        case .updateTags, .setArtwork, .createFolder, .renameItem, .moveItems, .trashItems: true
        default: false
        }
    }
}

extension MCPToolHandler {

    private enum Effect {
        case reads, controls, changes, destroys
    }

    nonisolated static let tools: [Tool] = [
        tool(.listLocations, "List Locations", .reads,
             "List the folders at the top of the library: this Mac, iCloud Drive, and folders the user added."),
        tool(.listFolder, "List Folder", .reads,
             "List the folders and files directly inside a folder, folders first.",
             ["folder_id": string("ID of the folder or location.")].merging(pagination) { $1 },
             required: ["folder_id"]),
        tool(.searchLibrary, "Search Library", .reads,
             "Find folders and files by name, including in subfolders.",
             [
                "query": string("Text to look for, ignoring case."),
                "folder_id": string("Folder to search in. Defaults to the whole library."),
                "type": option("Only return this type.", MCPSearchType.self),
                "match_tags": boolean("""
                Also match audio files by title, artist, album, album artist, genre and composer. Slower, since \
                every file is read (default false).
                """)
             ].merging(pagination) { $1 },
             required: ["query"]),
        tool(.getTrackInfo, "Get Track Info", .reads,
             "Read the tags, duration and format of up to 50 audio or video files.",
             ["file_ids": strings("IDs of the files.")], required: ["file_ids"]),
        tool(.getArtwork, "Get Artwork", .reads,
             "Get an audio file's cover art, or an image file from the library, as a JPEG.",
             [
                "file_id": string("ID of the audio or image file."),
                "max_dimension": integer("Longest side in pixels, from 64 to 2048 (default 512).")
             ], required: ["file_id"]),
        tool(.getLyrics, "Get Lyrics", .reads,
             "Get a track's lyrics from the .lrc file beside it or from its tags. Synced lyrics are in LRC format.",
             ["file_id": string("ID of the audio or video file.")], required: ["file_id"]),
        tool(.getNowPlaying, "Get Now Playing", .reads,
             "Get the current track, position, repeat mode and Level Volume setting."),
        tool(.getQueue, "Get Queue", .reads, "List the tracks in the playback queue.", pagination),
        tool(.play, "Play", .controls,
             "Replace the queue and start playing. Pass either file_ids or folder_id.",
             [
                "file_ids": strings("IDs of the audio or video files, in order. Up to 200."),
                "folder_id": string("Folder to play, including its subfolders."),
                "shuffle": boolean("Shuffle the tracks first (default false).")
             ]),
        tool(.addToQueue, "Add to Queue", .controls,
             "Add tracks to the queue, which starts playing if it was empty. Pass either file_ids or folder_id.",
             [
                "file_ids": strings("IDs of the audio or video files, in order. Up to 200."),
                "folder_id": string("Folder to add, including its subfolders."),
                "position": option("After the current track, or at the end (default last).", MCPQueuePosition.self)
             ]),
        tool(.controlPlayback, "Control Playback", .controls,
             """
             Play, pause, stop, or change track. Stopping also clears the queue. previous_track restarts the \
             track if it's more than 3 seconds in.
             """,
             ["action": option("What to do.", MCPPlaybackAction.self)], required: ["action"]),
        tool(.seek, "Seek", .controls,
             "Move within the current track. Pass either position_seconds or offset_seconds.",
             [
                "position_seconds": number("Seconds from the start of the track."),
                "offset_seconds": number("Seconds from the current position. Negative goes back.")
             ]),
        tool(.playQueueItem, "Play Queue Item", .controls, "Play a track that's already in the queue.",
             ["index": integer("Index in the queue, from 0.")], required: ["index"]),
        tool(.moveQueueItems, "Move Queue Items", .controls, "Reorder tracks in the queue without interrupting playback.",
             [
                "indexes": integers("Indexes of the tracks to move."),
                "before_index": integer("Current index of the track to put them before, or the queue's length for the end.")
             ], required: ["indexes", "before_index"]),
        tool(.removeFromQueue, "Remove from Queue", .controls,
             "Remove tracks from the queue, other than the current one. Files aren't deleted.",
             ["indexes": integers("Indexes of the tracks to remove.")], required: ["indexes"]),
        tool(.setPlaybackOptions, "Set Playback Options", .controls, "Change the repeat mode or Level Volume.",
             [
                "repeat_mode": option("What to repeat.", MCPRepeatMode.self),
                "level_volume": boolean("Whether to even out loudness between tracks.")
             ]),
        tool(.updateTags, "Update Tags", .destroys,
             """
             Write tags to up to 200 audio files. This changes the files immediately and can't be undone. Only the \
             tags passed are changed, and an empty string removes a tag. Text tags can use %fileName%, %folderName%, \
             %dashFront%, %dashBack%, %dotFront% and %dotBack% (parts of the file name around a dash or dot), and \
             track can be %trackNumber%.
             """,
             [
                "updates": .object([
                    "type": "array",
                    "description": "Changes to write. Use one update for each set of files that get the same tags.",
                    "items": schema([
                        "file_ids": strings("IDs of the audio files."),
                        "tags": tagSchema
                    ], required: ["file_ids", "tags"])
                ])
             ], required: ["updates"]),
        tool(.setArtwork, "Set Artwork", .destroys,
             """
             Replace or remove the cover art of up to 200 audio files. This changes the files immediately and can't \
             be undone. Pass one of image_file_id, image_base64 or remove.
             """,
             [
                "file_ids": strings("IDs of the audio files."),
                "image_file_id": string("ID of an image file in the library, up to 24 MB."),
                "image_base64": string("Base64 image data, up to 20 MB once decoded."),
                "remove": boolean("Remove the cover art.")
             ], required: ["file_ids"]),
        tool(.createFolder, "Create Folder", .changes, "Create a folder in the library.",
             [
                "parent_folder_id": string("Folder or location to create it in."),
                "name": string("Name of the folder.")
             ], required: ["parent_folder_id", "name"]),
        tool(.renameItem, "Rename Item", .changes,
             "Rename a file or folder. Returns its new ID. Files keep their extension.",
             ["item_id": string("ID of the file or folder."), "name": string("New name.")],
             required: ["item_id", "name"]),
        tool(.moveItems, "Move Items", .changes,
             "Move files and folders into a folder. Returns their new IDs. A number is added to names already in use.",
             [
                "item_ids": strings("IDs of the files and folders. Up to 200."),
                "folder_id": string("Folder or location to move them to.")
             ], required: ["item_ids", "folder_id"]),
        tool(.trashItems, "Move to Trash", .destroys,
             "Move files and folders to the Trash. Finder can't put them back itself, so the user has to drag them out.",
             ["item_ids": strings("IDs of the files and folders. Up to 200.")], required: ["item_ids"])
    ]

    // MARK: - Schemas

    nonisolated private static func tool(
        _ name: MCPToolName, _ title: String, _ effect: Effect, _ description: String,
        _ properties: [String: Value] = [:], required: [String] = []
    ) -> Tool {
        Tool(
            name: name.rawValue,
            description: description,
            inputSchema: schema(properties, required: required),
            title: title,
            annotations: .init(
                title: title,
                readOnlyHint: effect == .reads,
                destructiveHint: effect == .destroys,
                idempotentHint: effect == .reads,
                openWorldHint: false
            )
        )
    }

    nonisolated private static func schema(_ properties: [String: Value], required: [String] = []) -> Value {
        var schema: [String: Value] = [
            "type": "object",
            "properties": .object(properties),
            "additionalProperties": false
        ]
        if !required.isEmpty {
            schema["required"] = .array(required.map { .string($0) })
        }
        return .object(schema)
    }

    nonisolated private static var tagSchema: Value {
        var properties = Dictionary(uniqueKeysWithValues: MCPTagField.allCases.map { field -> (String, Value) in
            (field.rawValue, ["type": "string"])
        })
        properties["lyrics"] = string("Plain text, or LRC format for synced lyrics.")
        properties["compilation"] = boolean("Whether the track is part of a compilation.")
        return schema(properties)
    }

    nonisolated private static var pagination: [String: Value] {
        [
            "offset": integer("Number of items to skip (default 0)."),
            "limit": integer("Most items to return (default 100, up to 500).")
        ]
    }

    nonisolated private static func property(_ type: String, _ description: String) -> Value {
        ["type": .string(type), "description": .string(description)]
    }

    nonisolated private static func string(_ description: String) -> Value { property("string", description) }
    nonisolated private static func integer(_ description: String) -> Value { property("integer", description) }
    nonisolated private static func number(_ description: String) -> Value { property("number", description) }
    nonisolated private static func boolean(_ description: String) -> Value { property("boolean", description) }
    nonisolated private static func strings(_ description: String) -> Value { array(of: "string", description) }
    nonisolated private static func integers(_ description: String) -> Value { array(of: "integer", description) }

    nonisolated private static func array(of type: String, _ description: String) -> Value {
        ["type": "array", "description": .string(description), "items": ["type": .string(type)]]
    }

    nonisolated private static func option<T: RawRepresentable & CaseIterable>(
        _ description: String, _: T.Type
    ) -> Value where T.RawValue == String {
        [
            "type": "string",
            "description": .string(description),
            "enum": .array(T.allCases.map { .string($0.rawValue) })
        ]
    }
}
