import SwiftUI

/// Trims one audio or video file: a waveform with start and end handles, and their times above it.
struct TrimmerView: View {

    @Environment(\.dismiss) var dismiss
    @Environment(MediaPlayerManager.self) var mediaPlayer

    var file: FSFile
    /// Called after the file was trimmed or restored, so the file list can refresh.
    var onChange: () -> Void

    @State var model: TrimmerModel
    @State var isRestoreConfirmationPresented: Bool = false

    init(file: FSFile, onChange: @escaping () -> Void) {
        self.file = file
        self.onChange = onChange
        _model = State(initialValue: TrimmerModel(file: file))
    }

    var body: some View {
        NavigationStack {
            content
                .padding(.horizontal, 20.0)
                .padding(.vertical, 12.0)
                .frame(maxHeight: .infinity, alignment: .top)
                .navigationTitle(Text(verbatim: file.name))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .disabled(model.isSaving)
                .overlay {
                    if model.isSaving {
                        ProgressView(value: model.progress)
                            .progressViewStyle(.circular)
                            .controlSize(.large)
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(model.isSaving)
        .task {
            await load()
        }
        .onDisappear {
            model.player?.stop()
        }
        .alert("Trim.Error.Title", isPresented: Binding(get: { model.errorText != nil },
                                                         set: { if !$0 { model.errorText = nil } })) {
            Button("Shared.OK", role: .cancel) { }
        } message: {
            Text(verbatim: model.errorText ?? "")
        }
        .confirmationDialog("Trim.Restore", isPresented: $isRestoreConfirmationPresented,
                            titleVisibility: .visible) {
            Button("Trim.Restore", role: .destructive) {
                restoreOriginal()
            }
        } message: {
            Text("Trim.Restore.Message.\(file.name)")
        }
    }

    @ViewBuilder
    var content: some View {
        if let waveform = model.waveform {
            VStack(alignment: .center, spacing: 20.0) {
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
                .frame(height: 120.0)
                Picker("Trim.Mode", selection: $model.mode) {
                    Text("Trim.Mode.Preview").tag(TrimMode.preview)
                    Text("Trim.Action").tag(TrimMode.trim)
                }
                .pickerStyle(.segmented)
                if model.mode == .preview {
                    playButton
                }
                Text(model.originalFootnote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        } else if model.errorText == nil {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: 200.0)
        }
    }

    func timeLabel(_ title: LocalizedStringKey, _ time: TimeInterval, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2.0) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(verbatim: TrimTime.string(time))
                .font(.title3.monospacedDigit())
                .fontWeight(.semibold)
                .contentTransition(.numericText())
        }
    }

    var playButton: some View {
        Button {
            model.togglePreview()
        } label: {
            Image(systemName: model.player?.isPlaying == true ? "pause.fill" : "play.fill")
                .font(.title2)
                .frame(width: 56.0, height: 56.0)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel(Text(model.player?.isPlaying == true ? "Trim.Pause" : "Shared.Play"))
    }

    @ToolbarContentBuilder
    var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(role: .close) {
                dismiss()
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button {
                    model.copyTrim()
                } label: {
                    Label("Trim.Copy", systemImage: "doc.on.doc")
                }
                .disabled(model.waveform == nil)
                if CopiedTrim.clipboard != nil, model.waveform != nil {
                    Button {
                        if let pastedRange = model.pastedRange {
                            withAnimation(.snappy) {
                                model.range = pastedRange
                            }
                        }
                    } label: {
                        Label("Trim.Paste", systemImage: "doc.on.clipboard")
                    }
                    .disabled(model.pastedRange == nil)
                }
                if model.hasOriginal {
                    Divider()
                    Button(role: .destructive) {
                        isRestoreConfirmationPresented = true
                    } label: {
                        Label("Trim.Restore", systemImage: "arrow.uturn.backward")
                    }
                }
            } label: {
                Image(systemName: "ellipsis")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button(role: .confirm) {
                save()
            }
            .disabled(!model.canSave)
        }
    }

    // MARK: Actions

    func load() async {
        if mediaPlayer.isEnginePlaying() {
            mediaPlayer.pause()
        }
        await model.load()
    }

    func save() {
        // Locking the screen would suspend the app partway through the trim
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            defer { UIApplication.shared.isIdleTimerDisabled = false }
            if await model.save() {
                finish()
            }
        }
    }

    func restoreOriginal() {
        if model.restoreOriginal() {
            finish()
        }
    }

    func finish() {
        mediaPlayer.fileDidChangeOnDisk(atPath: file.path)
        onChange()
        dismiss()
    }
}
