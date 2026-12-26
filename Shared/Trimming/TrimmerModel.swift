import Foundation

/// The state of trimming one audio or video file, shared by the iOS and Mac trimmers.
@Observable
@MainActor
final class TrimmerModel {

    let file: FSFile
    private(set) var waveform: Waveform?
    private(set) var player: TrimPreviewPlayer?
    private(set) var hasOriginal = false
    private(set) var isSaving = false
    private(set) var progress: Double = 0
    var errorText: String?

    var range: ClosedRange<TimeInterval> = 0...0 {
        didSet {
            // Keep the playhead inside the selection
            if let player, !range.contains(player.currentTime) {
                player.seek(to: min(max(player.currentTime, range.lowerBound), range.upperBound))
            }
        }
    }

    var mode: TrimMode = .trim {
        didSet {
            if mode == .trim {
                player?.pause()
            }
        }
    }

    private var initialRange: ClosedRange<TimeInterval> = 0...0
    @ObservationIgnored private var source: TrimSource?

    private var fileURL: URL {
        URL(filePath: file.path)
    }

    init(file: FSFile) {
        self.file = file
    }

    var canSave: Bool {
        hasChanges && waveform != nil && !isSaving
    }

    private var hasChanges: Bool {
        abs(range.lowerBound - initialRange.lowerBound) > 0.005 ||
            abs(range.upperBound - initialRange.upperBound) > 0.005
    }

    /// Whether the selection covers the whole original, which undoes any trim.
    private var isFullLength: Bool {
        guard let waveform else { return false }
        return range.lowerBound < 0.005 && waveform.duration - range.upperBound < 0.005
    }

    var pastedRange: ClosedRange<TimeInterval>? {
        guard let waveform else { return nil }
        return CopiedTrim.clipboard?.range(forDuration: waveform.duration, anchor: .endOfFile)
    }

    var originalFootnote: String {
        if hasOriginal, let expiry = TrimBackups.expiryDate(for: fileURL) {
            return String(localized: "Trim.OriginalKeptUntil.\(expiry.formatted(date: .abbreviated, time: .omitted))")
        }
        return String(localized: "Trim.OriginalWillBeKept")
    }

    func copyTrim() {
        guard let waveform else { return }
        CopiedTrim.clipboard = CopiedTrim(range: range, duration: waveform.duration, sourceName: file.name)
    }

    func togglePreview() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
        } else {
            // Start over when the playhead is at the end of the selection
            if player.currentTime >= range.upperBound - 0.05 || player.currentTime < range.lowerBound {
                player.seek(to: range.lowerBound)
            }
            player.play(until: range.upperBound)
        }
    }

    func load() async {
        hasOriginal = TrimBackups.hasBackup(for: fileURL)
        do {
            let source = try MediaTrimmer.openSource(for: file)
            let waveform = try await WaveformLoader.load(url: source.url, isVideo: file.type == .video)
            self.source = source
            var initial = 0...waveform.duration
            if hasOriginal, let stored = TrimBackups.storedRange(for: fileURL),
               stored.upperBound <= waveform.duration + 0.01 {
                initial = stored.lowerBound...min(stored.upperBound, waveform.duration)
            }
            let player = TrimPreviewPlayer(url: source.url, isVideo: file.type == .video)
            player.currentTime = initial.lowerBound
            self.player = player
            range = initial
            initialRange = initial
            self.waveform = waveform
        } catch {
            errorText = error.localizedDescription
        }
    }

    /// Returns whether the file was trimmed, or restored if the selection covers the whole original.
    func save() async -> Bool {
        guard !(isFullLength && hasOriginal) else { return restoreOriginal() }
        player?.stop()
        isSaving = true
        progress = 0
        defer { isSaving = false }
        do {
            try await MediaTrimmer.trim(file, to: range) { value in
                Task { @MainActor in
                    self.progress = value
                }
            }
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    /// Returns whether the original was put back.
    func restoreOriginal() -> Bool {
        player?.stop()
        do {
            try MediaTrimmer.restoreOriginal(of: file)
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }
}
