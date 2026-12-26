import Foundation
import Videoglot

/// Manages subtitle and synced-lyrics discovery, track selection, and cue timing for the playing video.
/// Shared by both iOS (`MediaPlayerManager`) and macOS (`MacPlayer`).
@Observable
@MainActor
final class VideoSubtitleController {

    private(set) var videoURL: URL?
    private(set) var availableTracks: [VideoSubtitleTrack] = []
    /// The selected track ID, or `nil` when subtitles/lyrics are off.
    private(set) var selectedTrackID: String?
    /// The timed-text document rendered by Melodee's overlay until VLCKit has loaded it and draws it instead.
    private(set) var activeDocument: TimedTextDocument?
    /// The active subtitle or lyric text at the current playback time.
    private(set) var activeText: String?
    /// Plain (unsynced) embedded lyrics when the user chooses an unsynced lyrics track.
    private(set) var unsyncedLyrics: String?
    /// Whether the currently selected track is lyrics (rather than subtitles).
    var isShowingLyrics: Bool {
        selectedTrack?.isLyrics ?? false
    }

    var selectedTrack: VideoSubtitleTrack? {
        guard let selectedTrackID else { return nil }
        return availableTracks.first { $0.id == selectedTrackID }
    }

    /// Called whenever tracks change or selection changes (used by AppKit observers on Mac).
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored private weak var extendedVideoPlayer: ExtendedVideoPlayer?
    @ObservationIgnored private var vlcTracks: [ExtendedVideoPlayer.TextTrack] = []
    @ObservationIgnored private var sidecarTracks: [VideoSubtitleTrack] = []
    @ObservationIgnored private var embeddedLyricsTrack: VideoSubtitleTrack?
    @ObservationIgnored private var embeddedLyricsDocument: TimedTextDocument?
    @ObservationIgnored private var hasAppliedInitialSelection = false
    @ObservationIgnored private var lastKnownTime: TimeInterval = 0
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    /// The subtitle file VLCKit is drawing the selected sidecar or lyrics from.
    @ObservationIgnored private var renderedFileURL: URL?

    private static let renderedFilesURL = URL.temporaryDirectory
        .appending(path: "RenderedSubtitles", directoryHint: .isDirectory)

    init() {
        try? FileManager.default.removeItem(at: Self.renderedFilesURL)
    }

    // MARK: - Loading

    /// Loads sidecar files, embedded lyrics, and listens for VLCKit text tracks for a video.
    func loadForExtendedPlayer(videoURL: URL, extendedPlayer: ExtendedVideoPlayer) {
        resetState(for: videoURL)
        self.extendedVideoPlayer = extendedPlayer
        self.vlcTracks = extendedPlayer.textTracks

        let url = videoURL
        loadTask = Task { [weak self] in
            async let sidecars = Self.discoverSidecarTracks(for: url)
            async let lyricsDoc = EmbeddedLyrics.document(for: url)

            let resolvedSidecars = await sidecars
            let resolvedLyrics = await lyricsDoc

            guard !Task.isCancelled, let self, self.videoURL == url else { return }
            self.sidecarTracks = resolvedSidecars
            self.setEmbeddedLyricsDocument(resolvedLyrics)
            self.rebuildAvailableTracks(applyInitialPreference: true)
        }
    }

    /// Called when VLCKit discovers, updates, or removes embedded text tracks during playback.
    func updateExtendedTextTracks(_ tracks: [ExtendedVideoPlayer.TextTrack]) {
        guard let extendedVideoPlayer else { return }
        if activeDocument != nil, extendedVideoPlayer.isShowingTextFile {
            activeDocument = nil
            activeText = nil
        }
        guard tracks != vlcTracks else { return }
        vlcTracks = tracks
        // Re-evaluate initial selection once embedded tracks arrive if the user hasn't picked a track yet.
        let rememberedID = videoURL.flatMap { SubtitlePreferences.savedTrackID(for: $0.path(percentEncoded: false)) }
        let isRememberedTrackNew = rememberedID != selectedTrackID && tracks.contains { "vlc:\($0.id)" == rememberedID }
        let shouldAutoSelect = !hasAppliedInitialSelection || selectedTrackID == nil || isRememberedTrackNew
        rebuildAvailableTracks(applyInitialPreference: shouldAutoSelect)
    }

    /// Re-scans sidecar files and embedded lyrics after the user saves edits in the subtitle/lyrics editor.
    func reloadAfterEdit() {
        guard let url = videoURL else { return }
        let currentSelection = selectedTrackID
        loadTask?.cancel()
        loadTask = Task { [weak self] in
            async let sidecars = Self.discoverSidecarTracks(for: url)
            async let lyricsDoc = EmbeddedLyrics.document(for: url)
            let resolvedSidecars = await sidecars
            let resolvedLyrics = await lyricsDoc
            guard !Task.isCancelled, let self, self.videoURL == url else { return }
            self.sidecarTracks = resolvedSidecars
            self.setEmbeddedLyricsDocument(resolvedLyrics)
            self.rebuildAvailableTracks(applyInitialPreference: false)
            if let currentSelection {
                self.applySelection(currentSelection, persistPreference: false)
            }
        }
    }

    /// Clears all subtitle state when stopping or switching away from video.
    func clear() {
        resetState(for: nil)
    }

    // MARK: - Selection & Playback Tick

    /// Selects a subtitle or lyrics track by ID, or turns subtitles off when `trackID` is `nil`.
    func selectTrack(_ trackID: String?) {
        applySelection(trackID, persistPreference: true)
    }

    /// Updates the displayed overlay cue for `currentTime`. Call periodically during video playback and after seeks.
    func update(currentTime: TimeInterval) {
        lastKnownTime = currentTime
        guard let activeDocument else {
            if activeText != nil {
                activeText = nil
            }
            return
        }
        let nextText = activeDocument.activeText(at: currentTime)
        if nextText != activeText {
            activeText = nextText
        }
    }

    // MARK: - Internal

    private func resetState(for url: URL?) {
        loadTask?.cancel()
        loadTask = nil
        videoURL = url
        extendedVideoPlayer = nil
        removeRenderedFile()
        vlcTracks = []
        sidecarTracks = []
        embeddedLyricsTrack = nil
        embeddedLyricsDocument = nil
        availableTracks = []
        selectedTrackID = nil
        activeDocument = nil
        activeText = nil
        unsyncedLyrics = nil
        hasAppliedInitialSelection = false
        lastKnownTime = 0
        onChange?()
    }

    private func setEmbeddedLyricsDocument(_ document: TimedTextDocument?) {
        embeddedLyricsDocument = document
        guard let document, document.hasTimedCues || (document.unsyncedText?.isEmpty == false) else {
            embeddedLyricsTrack = nil
            return
        }
        let title = document.hasTimedCues
            ? String(localized: "Subtitles.EmbeddedSyncedLyrics")
            : String(localized: "Subtitles.EmbeddedLyrics")
        embeddedLyricsTrack = VideoSubtitleTrack(
            id: "embedded-lyrics",
            title: title,
            languageCode: document.languageCode,
            isLyrics: true,
            source: .embeddedLyrics(isSynced: document.hasTimedCues)
        )
    }

    private func rebuildAvailableTracks(applyInitialPreference: Bool) {
        var tracks: [VideoSubtitleTrack] = []

        for vlcTrack in vlcTracks {
            let title = Self.displayName(forVLCTrack: vlcTrack)
            tracks.append(VideoSubtitleTrack(
                id: "vlc:\(vlcTrack.id)",
                title: title,
                languageCode: vlcTrack.language,
                isLyrics: false,
                source: .vlcTextTrack(trackID: vlcTrack.id)
            ))
        }

        tracks.append(contentsOf: sidecarTracks)

        if let embeddedLyricsTrack {
            tracks.append(embeddedLyricsTrack)
        }

        availableTracks = tracks

        if applyInitialPreference, let videoURL {
            hasAppliedInitialSelection = true
            let initial = SubtitlePreferences.resolveInitialTrack(
                for: videoURL.path(percentEncoded: false),
                availableTracks: tracks
            )
            applySelection(initial?.id, persistPreference: false)
        } else {
            onChange?()
        }
    }

    private func applySelection(_ trackID: String?, persistPreference: Bool) {
        let track = trackID.flatMap { id in availableTracks.first { $0.id == id } }
        selectedTrackID = track?.id

        if persistPreference, let videoURL {
            SubtitlePreferences.saveSelection(track, for: videoURL.path(percentEncoded: false))
        }

        // Timed text from files and tags
        var document: TimedTextDocument?
        unsyncedLyrics = nil
        switch track?.source {
        case .sidecar(let sidecar):
            document = try? TimedTextCodec.parse(contentsOf: sidecar.url)
        case .embeddedLyrics(let isSynced):
            if isSynced {
                document = embeddedLyricsDocument
            } else {
                unsyncedLyrics = embeddedLyricsDocument?.unsyncedText
            }
        default:
            break
        }

        removeRenderedFile()
        if let extendedVideoPlayer {
            if let document, let fileURL = writeRenderedFile(document) {
                extendedVideoPlayer.showTextFile(fileURL)
            } else if case .vlcTextTrack(let vlcTrackID) = track?.source {
                extendedVideoPlayer.selectTextTrack(id: vlcTrackID)
            } else {
                extendedVideoPlayer.selectTextTrack(id: nil)
            }
        }

        activeDocument = document
        activeText = document?.activeText(at: lastKnownTime)
        onChange?()
    }

    /// Writes timed text in a format VLCKit reads, whatever format it came from.
    private func writeRenderedFile(_ document: TimedTextDocument) -> URL? {
        guard document.hasTimedCues else { return nil }
        let url = Self.renderedFilesURL.appending(path: "\(UUID().uuidString).srt")
        do {
            try FileManager.default.createDirectory(at: Self.renderedFilesURL, withIntermediateDirectories: true)
            try TimedTextCodec.serialize(document, as: .srt).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            debugPrint("Failed to write subtitles for VLCKit: \(error.localizedDescription)")
            return nil
        }
        renderedFileURL = url
        return url
    }

    private func removeRenderedFile() {
        guard let renderedFileURL else { return }
        try? FileManager.default.removeItem(at: renderedFileURL)
        self.renderedFileURL = nil
    }

    private static func displayName(forVLCTrack track: ExtendedVideoPlayer.TextTrack) -> String {
        var parts: [String] = []
        let trimmedName = track.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedName.isEmpty {
            parts.append(trimmedName)
        }
        if let lang = track.language?.trimmingCharacters(in: .whitespacesAndNewlines),
           !lang.isEmpty,
           let localized = Locale.current.localizedString(forIdentifier: lang) {
            let formatted = localized.capitalized(with: .current)
            if !parts.contains(where: { $0.localizedCaseInsensitiveContains(formatted) }) {
                parts.append(formatted)
            }
        }
        return parts.isEmpty ? track.id : parts.joined(separator: " · ")
    }

    private nonisolated static func discoverSidecarTracks(for videoURL: URL) async -> [VideoSubtitleTrack] {
        await Task.detached(priority: .utility) {
            SidecarTimedTextFile.discover(for: videoURL).map { sidecar in
                VideoSubtitleTrack(
                    id: "sidecar:\(sidecar.url.lastPathComponent)",
                    title: sidecar.displayName,
                    languageCode: sidecar.languageCode,
                    isLyrics: sidecar.format.isLyrics,
                    source: .sidecar(sidecar)
                )
            }
        }.value
    }
}
