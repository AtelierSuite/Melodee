//
//  TrimmerMacView.swift
//  Melodee
//

import SwiftUI

struct TrimmerMacView: View {

    var file: FSFile
    var onChange: () -> Void
    var onClose: () -> Void

    @State private var model: TrimmerModel
    @State private var isRestoreConfirmationPresented: Bool = false

    init(file: FSFile, onChange: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.file = file
        self.onChange = onChange
        self.onClose = onClose
        _model = State(initialValue: TrimmerModel(file: file))
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(verbatim: file.name)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.middle)
            content
                .frame(maxWidth: .infinity, minHeight: 250)
                .disabled(model.isSaving)
            buttons
        }
        .padding(20)
        .frame(width: 600)
        .task {
            await load()
        }
        .onDisappear {
            model.player?.stop()
        }
        .alert("Trim.Error.Title", isPresented: Binding(get: { model.errorText != nil },
                                                         set: { if !$0 { model.errorText = nil } })) {
            Button("Shared.OK", role: .cancel) {
                if model.waveform == nil {
                    onClose()
                }
            }
        } message: {
            Text(verbatim: model.errorText ?? "")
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
        if let waveform = model.waveform {
            VStack(spacing: 16) {
                HStack(alignment: .top) {
                    timeLabel("Trim.Start", model.range.lowerBound, alignment: .leading)
                    Spacer()
                    timeLabel("Trim.Length", model.range.upperBound - model.range.lowerBound, alignment: .center)
                    Spacer()
                    timeLabel("Trim.End", model.range.upperBound, alignment: .trailing)
                }
                WaveformTrimmer(
                    waveform: waveform,
                    range: $model.range,
                    playhead: model.player?.currentTime ?? model.range.lowerBound,
                    mode: model.mode
                ) { time, _ in
                    model.player?.seek(to: time)
                }
                .frame(height: 120)
                HStack(spacing: 12) {
                    Picker("Trim.Mode", selection: $model.mode) {
                        Text("Trim.Mode.Preview").tag(TrimMode.preview)
                        Text("Trim.Action").tag(TrimMode.trim)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                    playButton
                        .opacity(model.mode == .preview ? 1 : 0)
                        .disabled(model.mode != .preview)
                }
                Text(model.originalFootnote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if model.errorText == nil {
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
            model.togglePreview()
        } label: {
            Image(systemName: model.player?.isPlaying == true ? "pause.fill" : "play.fill")
                .frame(width: 16)
        }
        .keyboardShortcut(.space, modifiers: [])
        .help(Text(model.player?.isPlaying == true ? "Trim.Pause" : "Shared.Play"))
        .accessibilityLabel(Text(model.player?.isPlaying == true ? "Trim.Pause" : "Shared.Play"))
    }

    private var buttons: some View {
        HStack {
            Menu {
                Button("Trim.Copy") {
                    model.copyTrim()
                }
                Button("Trim.Paste") {
                    if let pastedRange = model.pastedRange {
                        model.range = pastedRange
                    }
                }
                .disabled(model.pastedRange == nil)
                if model.hasOriginal {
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
            .disabled(model.waveform == nil || model.isSaving)
            if model.isSaving {
                ProgressView(value: model.progress)
                    .frame(maxWidth: 160)
            }
            Spacer()
            Button("Shared.Cancel", role: .cancel) {
                onClose()
            }
            .keyboardShortcut(.cancelAction)
            .disabled(model.isSaving)
            Button("Trim.Action") {
                save()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(!model.canSave)
        }
    }

    // MARK: Actions

    private func load() async {
        let mainPlayer = MacServices.shared.player
        if mainPlayer.isPlaying {
            mainPlayer.pause()
        }
        await model.load()
    }

    private func save() {
        Task {
            if await model.save() {
                finish()
            }
        }
    }

    private func restoreOriginal() {
        if model.restoreOriginal() {
            finish()
        }
    }

    private func finish() {
        onChange()
        onClose()
    }
}
