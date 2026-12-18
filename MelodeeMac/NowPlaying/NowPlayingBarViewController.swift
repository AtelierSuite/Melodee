//
//  NowPlayingBarViewController.swift
//  Melodee
//

import AppKit
import SwiftUI

/// The bar below the browser that shows what's playing and controls playback.
final class NowPlayingBarViewController: NSViewController {

    private let player = MacServices.shared.player
    private let artworkView = NSImageView()
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let previousButton = NowPlayingBarViewController.button("backward.fill", "NowPlaying.Previous")
    private let playPauseButton = NowPlayingBarViewController.button("play.fill", "NowPlaying.Play")
    private let nextButton = NowPlayingBarViewController.button("forward.fill", "NowPlaying.Next")
    private let elapsedLabel = NSTextField(labelWithString: "")
    private let remainingLabel = NSTextField(labelWithString: "")
    private let progressBar = FlatProgressBar()
    private let subtitlesButton = NowPlayingBarViewController.button("captions.bubble", "Subtitles.MenuTitle")
    private let repeatButton = NowPlayingBarViewController.button("repeat", "NowPlaying.Repeat")
    private let queueButton = NowPlayingBarViewController.button("list.bullet", "NowPlaying.Queue")
    private var playerObserver: NSObjectProtocol?
    private var progressTimer: Timer?
    private let lyrics = AudioLyrics()
    private var lyricsPopover: NSPopover?
    private var queuePopover: NSPopover?

    private static let timeFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.minute, .second]
        formatter.zeroFormattingBehavior = .pad
        return formatter
    }()

    override func loadView() {
        artworkView.imageScaling = .scaleProportionallyUpOrDown
        artworkView.wantsLayer = true
        artworkView.layer?.cornerRadius = 6
        artworkView.layer?.masksToBounds = true
        // Clicking the artwork shows it over the whole screen, where it can turn into the visualizer
        artworkView.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(showVisualizer(_:))))
        artworkView.toolTip = MacText.shared("NowPlaying.ShowVisualizer")
        artworkView.setAccessibilityRole(.button)
        artworkView.setAccessibilityLabel(MacText.shared("NowPlaying.ShowVisualizer"))
        titleLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        subtitleLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        subtitleLabel.textColor = .secondaryLabelColor
        for label in [titleLabel, subtitleLabel] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        for label in [elapsedLabel, remainingLabel] {
            label.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
            label.textColor = .secondaryLabelColor
        }
        remainingLabel.alignment = .right
        playPauseButton.symbolConfiguration = .init(pointSize: 20, weight: .regular)
        progressBar.onScrub = { [weak self] time in
            self?.showTimes(currentTime: time)
        }
        progressBar.onSeek = { [weak self] time in
            self?.player.seek(to: time)
        }
        let targets: [(NSControl, Selector)] = [
            (previousButton, #selector(previousTrack(_:))),
            (playPauseButton, #selector(togglePlayPause(_:))),
            (nextButton, #selector(nextTrack(_:))),
            (subtitlesButton, #selector(showSubtitlesMenu(_:))),
            (repeatButton, #selector(cycleRepeatMode(_:))),
            (queueButton, #selector(toggleQueue(_:)))
        ]
        for (control, action) in targets {
            control.target = self
            control.action = action
        }

        // Title and artist on one line above the seek bar, as in Music's playback area
        let titleRow = NSStackView(views: [titleLabel, subtitleLabel])
        titleRow.spacing = 6
        titleRow.alignment = .firstBaseline
        let progressStack = NSStackView(views: [elapsedLabel, progressBar, remainingLabel])
        progressStack.spacing = 8
        progressStack.alignment = .centerY
        let infoStack = NSStackView(views: [titleRow, progressStack])
        infoStack.orientation = .vertical
        infoStack.alignment = .leading
        infoStack.spacing = 4
        infoStack.setHuggingPriority(NSLayoutConstraint.Priority(1), for: .horizontal)
        let transportStack = NSStackView(views: [previousButton, playPauseButton, nextButton])
        transportStack.spacing = 10
        let barStack = NSStackView(views: [transportStack, artworkView, infoStack, subtitlesButton, repeatButton, queueButton])
        barStack.spacing = 14
        barStack.alignment = .centerY
        barStack.distribution = .fill
        barStack.setCustomSpacing(10, after: artworkView)
        barStack.setCustomSpacing(10, after: subtitlesButton)
        barStack.setCustomSpacing(10, after: repeatButton)
        // Only the title and seek bar stretch, so the controls stay packed at the edges
        for fixedView in [transportStack, artworkView, subtitlesButton, repeatButton, queueButton] {
            fixedView.setContentHuggingPriority(.required, for: .horizontal)
        }
        progressBar.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let contentView = NSView()
        barStack.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(barStack)
        let container = DropGlassView()
        container.contentView = contentView
        // Dropping audio and video files and folders on the bar adds them to the end of the queue
        container.canDrop = { urls in
            !FilesystemManager.playableFiles(for: urls, types: [.audio, .video]).isEmpty
        }
        container.onDrop = { [weak self] urls in
            let files = FilesystemManager.playableFiles(for: urls, types: [.audio, .video])
            guard !files.isEmpty else { return false }
            self?.player.playLast(files)
            return true
        }
        NSLayoutConstraint.activate([
            barStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            barStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8),
            barStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            barStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            artworkView.widthAnchor.constraint(equalToConstant: 40),
            artworkView.heightAnchor.constraint(equalToConstant: 40),
            progressStack.widthAnchor.constraint(equalTo: infoStack.widthAnchor),
            infoStack.widthAnchor.constraint(greaterThanOrEqualToConstant: 200),
            progressBar.widthAnchor.constraint(greaterThanOrEqualToConstant: 120),
            elapsedLabel.widthAnchor.constraint(equalToConstant: 40),
            remainingLabel.widthAnchor.constraint(equalToConstant: 44)
        ])
        view = container
        playerObserver = NotificationCenter.default.addObserver(
            forName: MacPlayer.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updatePlayerState()
            }
        }
        updatePlayerState()
    }

    /// Keeps the glass a capsule at whatever height the bar ends up.
    override func viewDidLayout() {
        super.viewDidLayout()
        // Setting the radius lays the bar out again, so only set it when it changes
        let radius = view.bounds.height / 2
        if let glass = view as? NSGlassEffectView, glass.cornerRadius != radius {
            glass.cornerRadius = radius
        }
    }

    private static func button(_ symbolName: String, _ labelKey: String) -> NSButton {
        let label = MacText.string(labelKey)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: label) ?? NSImage()
        let button = NSButton(image: image, target: nil, action: nil)
        button.isBordered = false
        button.toolTip = label
        button.symbolConfiguration = .init(pointSize: 14, weight: .regular)
        return button
    }

    private func updatePlayerState() {
        let metadata = player.metadata
        titleLabel.stringValue = metadata?.title ?? MacText.string("NowPlaying.NotPlaying")
        subtitleLabel.stringValue = metadata?.subtitle ?? ""
        subtitleLabel.isHidden = metadata == nil
        artworkView.image = metadata?.artwork ?? NSImage(named: "Album.Generic")
        if metadata?.artwork == nil, let file = player.currentFile, file.type == .video {
            showVideoThumbnail(for: file)
        }
        let isPlaying = player.isPlaying
        let playPauseKey = isPlaying ? "NowPlaying.Pause" : "NowPlaying.Play"
        playPauseButton.image = NSImage(
            systemSymbolName: isPlaying ? "pause.fill" : "play.fill",
            accessibilityDescription: MacText.string(playPauseKey)
        )
        playPauseButton.toolTip = MacText.string(playPauseKey)
        playPauseButton.isEnabled = player.canPlay
        updateSkipButtons()
        updateSubtitlesButton()
        updateRepeatButton()
        updateProgress()
        if isPlaying {
            startProgressTimer()
        } else {
            progressTimer?.invalidate()
            progressTimer = nil
        }
        (queuePopover?.contentViewController as? QueueViewController)?.reload()
    }

    /// Videos have no album art, so show a frame from the video instead.
    private func showVideoThumbnail(for file: FSFile) {
        if let thumbnail = ThumbnailCache.shared.cachedThumbnail(for: file) {
            artworkView.image = thumbnail
            return
        }
        let scale = view.window?.backingScaleFactor ?? 2
        Task { [weak self] in
            let thumbnail = await ThumbnailCache.shared.thumbnail(for: file, size: 40, scale: scale)
            guard let self, let thumbnail, self.player.currentFile?.path == file.path else { return }
            self.artworkView.image = thumbnail
        }
    }

    private func updateSubtitlesButton() {
        subtitlesButton.isHidden = player.currentFile == nil
        if let file = player.currentFile, file.type == .audio {
            let label = MacText.shared("Tag.Lyrics")
            subtitlesButton.image = NSImage(systemSymbolName: "quote.bubble", accessibilityDescription: label)
            subtitlesButton.toolTip = label
            subtitlesButton.contentTintColor = .secondaryLabelColor
            if lyricsPopover?.isShown == true { lyrics.load(file.path) }
            return
        }
        lyricsPopover?.close()
        let isActive = player.subtitleController.selectedTrackID != nil
        let symbolName = isActive ? "captions.bubble.fill" : "captions.bubble"
        let label = MacText.shared("Subtitles.MenuTitle")
        subtitlesButton.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: label)
        subtitlesButton.toolTip = label
        subtitlesButton.contentTintColor = isActive ? .controlAccentColor : .secondaryLabelColor
    }

    @objc private func showSubtitlesMenu(_ sender: NSButton) {
        if let file = player.currentFile, file.type == .audio {
            if let lyricsPopover, lyricsPopover.isShown {
                lyricsPopover.close()
                return
            }
            lyrics.load(file.path, force: true)
            let content = AudioLyricsView(lyrics: lyrics, currentTime: { [player] in
                player.playbackTime?.currentTime ?? 0
            }, seek: { [player] in player.seek(to: $0) })
                .frame(width: 360, height: 420)
            let popover = NSPopover()
            popover.behavior = .transient
            popover.contentViewController = NSHostingController(rootView: content)
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
            lyricsPopover = popover
            return
        }
        let menu = NSMenu()
        SubtitleMenuBuilder.populate(menu, player: player, target: NSApp.delegate as? AppDelegate)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 6), in: sender)
    }

    private func updateRepeatButton() {
        let symbolName = player.repeatMode == .single ? "repeat.1" : "repeat"
        repeatButton.image = NSImage(systemSymbolName: symbolName,
                                     accessibilityDescription: MacText.string("NowPlaying.Repeat"))
        repeatButton.contentTintColor = player.repeatMode == .none ? .secondaryLabelColor : .controlAccentColor
    }

    private func updateProgress() {
        guard let time = player.playbackTime else {
            progressBar.doubleValue = 0
            progressBar.isEnabled = false
            elapsedLabel.stringValue = "--:--"
            remainingLabel.stringValue = "--:--"
            return
        }
        progressBar.isEnabled = player.supportsSeeking
        progressBar.maxValue = time.totalTime
        // Leave the bar and times alone while they're being dragged
        guard !progressBar.isDragging else { return }
        progressBar.doubleValue = time.currentTime
        showTimes(currentTime: time.currentTime)
    }

    private func showTimes(currentTime: TimeInterval) {
        let totalTime = progressBar.maxValue
        elapsedLabel.stringValue = Self.timeFormatter.string(from: currentTime) ?? ""
        remainingLabel.stringValue = "-" + (Self.timeFormatter.string(from: max(totalTime - currentTime, 0)) ?? "")
    }

    private func startProgressTimer() {
        guard progressTimer == nil else { return }
        progressTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateProgress()
            }
        }
    }

    @objc private func previousTrack(_ sender: Any?) {
        if player.skipsByInterval {
            player.skipBackward()
        } else {
            player.backToPreviousTrack()
        }
    }

    @objc private func togglePlayPause(_ sender: Any?) {
        player.togglePlayPause()
    }

    @objc private func nextTrack(_ sender: Any?) {
        if player.skipsByInterval {
            player.skipForward()
        } else {
            player.skipToNextTrack()
        }
    }

    @objc private func showVisualizer(_ sender: Any?) {
        // Videos show in their own window, and play outside the audio engine the visualizer listens to
        guard player.currentFile != nil, !player.isPlayingVideo else { return }
        VisualizerWindowController.shared.show(over: view.window)
    }

    @objc private func cycleRepeatMode(_ sender: Any?) {
        player.cycleRepeatMode()
    }

    @objc func toggleQueue(_ sender: Any?) {
        if let queuePopover, queuePopover.isShown {
            queuePopover.close()
            return
        }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = QueueViewController()
        popover.show(relativeTo: queueButton.bounds, of: queueButton, preferredEdge: .maxY)
        queuePopover = popover
    }
}

extension NowPlayingBarViewController {

    /// Shows the previous and next buttons as skipping within the file or changing tracks,
    /// following the skip button mode.
    private func updateSkipButtons() {
        if player.skipsByInterval {
            configure(previousButton, symbolName: "gobackward.15", labelKey: "NowPlaying.SkipBackward",
                      isEnabled: player.supportsSeeking)
            configure(nextButton, symbolName: "goforward.15", labelKey: "NowPlaying.SkipForward",
                      isEnabled: player.supportsSeeking)
        } else {
            configure(previousButton, symbolName: "backward.fill", labelKey: "NowPlaying.Previous",
                      isEnabled: player.canGoToPreviousTrack)
            configure(nextButton, symbolName: "forward.fill", labelKey: "NowPlaying.Next",
                      isEnabled: player.canGoToNextTrack)
        }
    }

    private func configure(_ button: NSButton, symbolName: String, labelKey: String, isEnabled: Bool) {
        let label = MacText.string(labelKey)
        button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: label)
        button.toolTip = label
        button.isEnabled = isEnabled
    }
}
