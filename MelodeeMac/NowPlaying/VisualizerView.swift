//
//  VisualizerView.swift
//  Melodee
//

import AppKit
import SwiftUI

/// What the visualizer window shows, kept up to date with the player by `VisualizerWindowController`.
@Observable
@MainActor
final class VisualizerModel {

    var artwork: NSImage?
    var title: String = ""
    var subtitle: String = ""
    var isPlaying: Bool = false
    var isShown: Bool = false
    var showsVisualizer: Bool = false
    var isChoosingStyle: Bool = false
}

/// Click the canvas to switch between artwork and the live visualizer.
struct VisualizerView: View {

    @Bindable var model: VisualizerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @AppStorage(NPVisualizerStyle.storageKey) private var style: NPVisualizerStyle = .bars
    @State private var palette: [Color] = []
    @State private var history = NPVisualizerHistory()
    @State private var isAnalysing: Bool = false

    private let player = MacServices.shared.player

    private var shouldAnalyse: Bool {
        model.isShown && model.showsVisualizer
    }

    private var artworkImage: Image {
        if let artwork = model.artwork {
            Image(nsImage: artwork)
        } else {
            Image("Album.Generic")
        }
    }

    var body: some View {
        ZStack {
            PlaybackBackdrop(artwork: model.artwork, opacity: model.showsVisualizer ? 0.45 : 0.6)
            if model.showsVisualizer {
                visualizer
                    .transition(.opacity)
            } else {
                artwork
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .toolbar {
            ToolbarSpacer(.flexible, placement: .primaryAction)
            ToolbarItem(placement: .primaryAction) {
                Button(switchLabel, systemImage: model.isChoosingStyle ? "chevron.backward" : "arrow.left.arrow.right") {
                    withAnimation(switchAnimation) {
                        model.showsVisualizer = true
                        model.isChoosingStyle.toggle()
                    }
                }
                .help(switchLabel)
            }
        }
        .onChange(of: shouldAnalyse, initial: true) { _, newValue in
            setAnalysing(newValue)
        }
        .onDisappear {
            setAnalysing(false)
        }
        .task(id: model.artwork.map(ObjectIdentifier.init)) {
            await updatePalette()
        }
    }

    // MARK: Artwork

    private var artwork: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width * 0.6, geometry.size.height * 0.6)
            VStack(spacing: 28.0) {
                artworkImage
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: side, maxHeight: side)
                    .clipShape(RoundedRectangle(cornerRadius: 16.0))
                    .overlay {
                        RoundedRectangle(cornerRadius: 16.0)
                            .stroke(.white.opacity(0.2), lineWidth: 0.5)
                    }
                    .shadow(color: .black.opacity(0.45), radius: 30.0, y: 12.0)
                    .contentShape(RoundedRectangle(cornerRadius: 16.0))
                    .onTapGesture {
                        setShowsVisualizer(true)
                    }
                    .accessibilityElement()
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(String(localized: "NowPlaying.ShowVisualizer"))
                    .accessibilityAction {
                        setShowsVisualizer(true)
                    }
                VStack(spacing: 6.0) {
                    Text(verbatim: model.title)
                        .font(.system(size: 26.0, weight: .bold))
                    if !model.subtitle.isEmpty {
                        Text(verbatim: model.subtitle)
                            .font(.system(size: 18.0))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                .foregroundStyle(.white)
                .lineLimit(1)
                .frame(maxWidth: side * 1.4)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    // MARK: Visualizer

    private var visualizer: some View {
        let isPlaying = model.isPlaying
        let colors = NPVisualizerStyle.barColors(for: palette)
        let style = style
        let history = history
        return TimelineView(.animation(paused: !shouldAnalyse)) { timeline in
            // Analysed once a frame, and shared by every style drawn in the frame
            let time = timeline.date.timeIntervalSinceReferenceDate
            let levels = player.spectrumAnalyzer.levels(at: time, isPlaying: isPlaying)
            let frame = NPVisualizerFrame(bands: levels.bands, time: time, colors: colors, history: history)
            let _ = history.record(levels.bands, at: time)
            if model.isChoosingStyle {
                NPVisualizerPicker(frame: frame, selection: style) { newStyle in
                    choose(newStyle)
                }
                .transition(.opacity.combined(with: .scale(scale: 1.15)))
            } else {
                NPVisualizerCanvas(style: style, frame: frame)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        setShowsVisualizer(false)
                    }
                    .accessibilityElement()
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(String(localized: "NowPlaying.ShowArtwork"))
                    .accessibilityAction {
                        setShowsVisualizer(false)
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.85)))
            }
        }
    }

    private func setShowsVisualizer(_ showsVisualizer: Bool) {
        withAnimation(.easeInOut(duration: 0.6)) {
            model.showsVisualizer = showsVisualizer
            if !showsVisualizer {
                model.isChoosingStyle = false
            }
        }
    }

    // MARK: Controls

    private var switchLabel: String {
        model.isChoosingStyle ? String(localized: "Shared.Cancel") : String(localized: "NowPlaying.ChooseVisualizer")
    }

    private var switchAnimation: Animation {
        reduceMotion ? .easeInOut(duration: 0.25) : .spring(duration: 0.45, bounce: 0.2)
    }

    private func choose(_ newStyle: NPVisualizerStyle) {
        style = newStyle
        withAnimation(switchAnimation) {
            model.isChoosingStyle = false
        }
    }

    // MARK: Colors

    private func updatePalette() async {
        guard let cgImage = model.artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            withAnimation { palette = [] }
            return
        }
        let colors = await Task.detached(priority: .utility) {
            ImagePalette.prominentColors(in: cgImage, count: 2)
        }.value
        guard !Task.isCancelled else { return }
        withAnimation { palette = colors }
    }

    // MARK: Analysis

    private func setAnalysing(_ newValue: Bool) {
        guard newValue != isAnalysing else { return }
        isAnalysing = newValue
        if newValue {
            player.startSpectrumAnalysis()
        } else {
            player.stopSpectrumAnalysis()
        }
    }
}
