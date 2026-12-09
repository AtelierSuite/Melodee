//
//  TrimmerMacView.swift
//  Melodee
//

import SwiftUI

struct TrimmerMacView: View {

    var file: FSFile
    var onChange: () -> Void
    var onClose: () -> Void

    @State private var source: TrimSource?
    @State private var waveform: Waveform?
    @State private var player: TrimPreviewPlayer?
    @State private var range: ClosedRange<TimeInterval> = 0...0
    @State private var initialRange: ClosedRange<TimeInterval> = 0...0
    @State private var mode: TrimMode = .trim
    @State private var hasOriginal: Bool = false
    @State private var isSaving: Bool = false
    @State private var progress: Double = 0
    @State private var errorText: String?
    @State private var isRestoreConfirmationPresented: Bool = false

    private var hasChanges: Bool {
        abs(range.lowerBound - initialRange.lowerBound) > 0.005 ||
            abs(range.upperBound - initialRange.upperBound) > 0.005
    }

    private var isFullLength: Bool {
        guard let waveform else { return false }
        return range.lowerBound < 0.005 && waveform.duration - range.upperBound < 0.005
    }

    private var pastedRange: ClosedRange<TimeInterval>? {
        guard let waveform else { return nil }
        return CopiedTrim.clipboard?.range(forDuration: waveform.duration, anchor: .endOfFile)
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(verbatim: file.name)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.middle)
            content
                .frame(maxWidth: .infinity, minHeight: 250)
                .disabled(isSaving)
            buttons
        }
        .padding(20)
        .frame(width: 600)
        .task {
            await load()
        }
        .onDisappear {
            player?.stop()
        }
        .onChange(of: mode) { _, newMode in
            if newMode == .trim {
                player?.pause()
            }
        }
        .onChange(of: range) { _, newRange in
            if let player, !newRange.contains(player.currentTime) {
                player.seek(to: min(max(player.currentTime, newRange.lowerBound), newRange.upperBound))
            }
        }
        .alert("Trim.Error.Title", isPresented: Binding(get: { errorText != nil },
                                                         set: { if !$0 { errorText = nil } })) {
            Button("Shared.OK", role: .cancel) {
                if waveform == nil {
                    onClose()
                }
            }
        } message: {
            Text(verbatim: errorText ?? "")
        }
        .confirmationDialog("Trim.Restore", isPresented: $isRestoreConfirmationPresented) {
            Button("Trim.Restore", role: .destructive) {
                restoreOriginal()
            }
        } message: {
            Text("Trim.Restore.Message.\(file.name)")
        }
    }

    @ViewBuilder
    private var content: some View {
        if let waveform {
            VStack(spacing: 16) {
                HStack(alignment: .top) {
                    timeLabel("Trim.Start", range.lowerBound, alignment: .leading)
                    Spacer()
                    timeLabel("Trim.Length", range.upperBound - range.lowerBound, alignment: .center)
                    Spacer()
                    timeLabel("Trim.End", range.upperBound, alignment: .trailing)
                }
                WaveformTrimmer(
                    waveform: waveform,
                    range: $range,
                    playhead: player?.currentTime ?? range.lowerBound,
                    mode: mode
                ) { time, _ in
                    player?.seek(to: time)
                }
                .frame(height: 120)
                HStack(spacing: 12) {
                    Picker("Trim.Mode", selection: $mode) {
                        Text("Trim.Mode.Preview").tag(TrimMode.preview)
                        Text("Trim.Action").tag(TrimMode.trim)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    playButton
                        .opacity(mode == .preview ? 1 : 0)
                        .disabled(mode != .preview)
                }
                Text(originalFootnote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if errorText == nil {
            ProgressView()
        }
    }

    private func timeLabel(_ title: LocalizedStringKey, _ time: TimeInterval,
                           alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(verbatim: TrimTime.string(time))
                .font(.title3.monospacedDigit())
                .fontWeight(.semibold)
        }
    }

    private var playButton: some View {
        Button {
            togglePreview()
        } label: {
            Image(systemName: player?.isPlaying == true ? "pause.fill" : "play.fill")
                .frame(width: 16)
        }
        .keyboardShortcut(.space, modifiers: [])
        .help(Text(player?.isPlaying == true ? "Trim.Pause" : "Shared.Play"))
        .accessibilityLabel(Text(player?.isPlaying == true ? "Trim.Pause" : "Shared.Play"))
    }

    private var originalFootnote: String {
        if hasOriginal, let expiry = TrimBackups.expiryDate(for: URL(filePath: file.path)) {
            return String(localized: "Trim.OriginalKeptUntil.\(expiry.formatted(date: .abbreviated, time: .omitted))")
        }
        return String(localized: "Trim.OriginalWillBeKept")
    }

    private var buttons: some View {
        HStack {
            Menu {
                Button("Trim.Copy") {
                    if let waveform {
                        CopiedTrim.clipboard = CopiedTrim(range: range, duration: waveform.duration,
                                                          sourceName: file.name)
                    }
                }
                Button("Trim.Paste") {
                    if let pastedRange {
                        range = pastedRange
                    }
                }
                .disabled(pastedRange == nil)
                if hasOriginal {
                    Divider()
                    Button("Trim.Restore", role: .destructive) {
                        isRestoreConfirmationPresented = true
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .disabled(waveform == nil || isSaving)
            if isSaving {
                ProgressView(value: progress)
                    .frame(maxWidth: 160)
            }
            Spacer()
            Button("Shared.Cancel", role: .cancel) {
                onClose()
            }
            .keyboardShortcut(.cancelAction)
            .disabled(isSaving)
            Button("Trim.Action") {
                save()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!hasChanges || waveform == nil || isSaving)
        }
    }

    // MARK: Actions

    private func togglePreview() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
        } else {
            if player.currentTime >= range.upperBound - 0.05 || player.currentTime < range.lowerBound {
                player.seek(to: range.lowerBound)
            }
            player.play(until: range.upperBound)
        }
    }

    private func load() async {
        let mainPlayer = MacServices.shared.player
        if mainPlayer.isPlaying {
            mainPlayer.pause()
        }
        let fileURL = URL(filePath: file.path)
        hasOriginal = TrimBackups.hasBackup(for: fileURL)
        do {
            let source = try MediaTrimmer.openSource(for: file)
            let waveform = try await WaveformLoader.load(url: source.url, isVideo: file.type == .video)
            self.source = source
            player = TrimPreviewPlayer(url: source.url, isVideo: file.type == .video)
            var initial = 0...waveform.duration
            if hasOriginal, let stored = TrimBackups.storedRange(for: fileURL),
               stored.upperBound <= waveform.duration + 0.01 {
                initial = stored.lowerBound...min(stored.upperBound, waveform.duration)
            }
            range = initial
            initialRange = initial
            player?.currentTime = initial.lowerBound
            self.waveform = waveform
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func save() {
        player?.stop()
        isSaving = true
        progress = 0
        let range = range
        let restoresOriginal = isFullLength && hasOriginal
        Task {
            do {
                if restoresOriginal {
                    try MediaTrimmer.restoreOriginal(of: file)
                } else {
                    try await MediaTrimmer.trim(file, to: range) { value in
                        Task { @MainActor in
                            progress = value
                        }
                    }
                }
                isSaving = false
                onChange()
                onClose()
            } catch {
                isSaving = false
                errorText = error.localizedDescription
            }
        }
    }

    private func restoreOriginal() {
        player?.stop()
        do {
            try MediaTrimmer.restoreOriginal(of: file)
            onChange()
            onClose()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
