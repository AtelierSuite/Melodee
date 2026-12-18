import AVKit
import SwiftUI

/// How the artwork is arranged against the rest of the Now Playing controls.
enum NPControllerLayout: Equatable {
    /// The artwork above the track details, seek bar and playback controls.
    case stacked
    /// The artwork beside the track details, with the seek bar and playback controls below them.
    case artworkBesideDetails(artworkSize: CGFloat)
    /// The artwork down one side, with everything else beside it.
    case artworkBesideControls(artworkSize: CGFloat)

    var isArtworkBesideControls: Bool {
        if case .artworkBesideControls = self { return true }
        return false
    }
}

struct NPControllerSection: View {

    @Environment(MediaPlayerManager.self) var mediaPlayer

    @Binding var albumArt: Image
    var layout: NPControllerLayout = .stacked
    /// Space above the controls, such as room for the sheet's grabber.
    var topPadding: CGFloat = 0.0
    @State var currentDuration: TimeInterval = .zero
    @State var totalDuration: TimeInterval = .zero
    @State var isSeekbarSeeking: Bool = false
    /// Drives showing the additional controls. App storage changes don't carry the animation they were made in,
    /// so they're shown from this state and the stored value is updated alongside it.
    @State var isAdditionalControlsExpanded: Bool =
        UserDefaults.standard.bool(forKey: NPAdditionalControls.isExpandedKey)
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    /// Whether the video is shown full screen. The full screen video takes the video view while it's shown.
    /// Presented by Now Playing rather than here, as rows in its list are rebuilt on rotating, which would close it.
    @Binding var isVideoFullScreen: Bool
    /// Where the video is, for the full screen video to grow out of and shrink back into.
    var videoFrame: NPScreenFrameReference
    /// Opens the lyrics and subtitle editor for the playing video.
    var onEditSubtitles: (() -> Void)? = nil
    @State private var showsLyrics = false
    @AppStorage("NowPlaying.ShowsVisualizer") private var showsVisualizer = false
    let onOpenEqualizer: () -> Void
    let onOpenLevelVolume: () -> Void

    let updateTimer = Timer.publish(every: 0.25, on: .current, in: .common).autoconnect()

    private enum DisplayMode { case artwork, visualizer, lyrics }

    private var displayMode: Binding<DisplayMode> {
        Binding {
            showsLyrics ? .lyrics : (showsVisualizer ? .visualizer : .artwork)
        } set: { mode in
            showsLyrics = mode == .lyrics
            if !showsLyrics { showsVisualizer = mode == .visualizer }
        }
    }

    var body: some View {
        Section {
            VStack(spacing: 16) {
                if mediaPlayer.currentlyPlayingFile()?.type == .audio {
                    Picker(selection: displayMode) {
                        Text("OnlineLookup.AlbumArt").tag(DisplayMode.artwork)
                        Text("NowPlaying.Visualizer").tag(DisplayMode.visualizer)
                        Text("Tag.Lyrics").tag(DisplayMode.lyrics)
                    } label: {
                        Text("NowPlaying.DisplayMode")
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 440)
                }

                switch layout {
                case .stacked:
                    VStack(alignment: .center, spacing: 16.0) {
                        // Keep the List row stable while the slider takes width from the artwork.
                        Color.clear
                            .aspectRatio(artworkAspectRatio, contentMode: .fit)
                            .overlay { artworkWithMixVolume }
                            .padding(.bottom, 4.0)
                        trackDetails
                        seekBar
                        playbackControls
                    }
                case .artworkBesideDetails(let artworkSize):
                    VStack(alignment: .center, spacing: 16.0) {
                        HStack(alignment: .center, spacing: 16.0) {
                            artworkWithMixVolume
                                .frame(width: artworkFrame(fitting: artworkSize).width + mixVolumeWidth,
                                       height: artworkFrame(fitting: artworkSize).height)
                            trackDetails
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        seekBar
                        playbackControls
                    }
                case .artworkBesideControls(let artworkSize):
                    HStack(alignment: .center, spacing: 32.0) {
                        artworkWithMixVolume
                            .frame(width: artworkFrame(fitting: artworkSize).width + mixVolumeWidth,
                                   height: artworkFrame(fitting: artworkSize).height)
                        VStack(alignment: .center, spacing: 16.0) {
                            trackDetails
                            seekBar
                            playbackControls
                            if isAdditionalControlsExpanded {
                                NPAdditionalControls(onOpenEqualizer: onOpenEqualizer,
                                                     onOpenLevelVolume: onOpenLevelVolume)
                                    .transition(NPAdditionalControlsTransition(reduceMotion: reduceMotion))
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .animation(.smooth(duration: 0.4), value: mediaPlayer.playbackMode)
            .padding([.top, .bottom])
            .padding(.top, topPadding)
            // Below the whole width, the additional controls are a row of their own, so the list
            // animates them in and out and slides the queue along with them
            if isAdditionalControlsExpanded, !layout.isArtworkBesideControls {
                NPAdditionalControls(onOpenEqualizer: onOpenEqualizer,
                                     onOpenLevelVolume: onOpenLevelVolume)
                    .padding(.bottom)
            }
        }
        .onChange(of: isAdditionalControlsExpanded) { _, isExpanded in
            UserDefaults.standard.set(isExpanded, forKey: NPAdditionalControls.isExpandedKey)
        }
        .onReceive(updateTimer, perform: { _ in
            if !isSeekbarSeeking {
                if mediaPlayer.isPlaybackActive, let time = mediaPlayer.playbackTime() {
                    currentDuration = time.currentTime
                    totalDuration = time.totalTime
                } else {
                    currentDuration = .zero
                    totalDuration = .zero
                }
            }
        })
    }

    var artwork: some View {
        ZStack {
            Color.clear
            if mediaPlayer.isCurrentlyPlayingVideo() {
                Group {
                    if mediaPlayer.activeVideoEngine == .extended {
                        NPExtendedVideoSurface(isActive: !mediaPlayer.isVideoFullScreen)
                    } else {
                        NPVideoSurface(isActive: !mediaPlayer.isVideoFullScreen)
                    }
                }
                .aspectRatio(mediaPlayer.videoAspectRatio ?? 1.0, contentMode: .fit)
                .background(NPScreenFrameReader(reference: videoFrame))
                .overlay {
                    if !mediaPlayer.isVideoFullScreen {
                        SubtitleOverlayView(
                            text: mediaPlayer.subtitleController.activeText,
                            isLyrics: mediaPlayer.subtitleController.isShowingLyrics,
                            unsyncedLyrics: mediaPlayer.subtitleController.unsyncedLyrics,
                            isCompact: true,
                            bottomPadding: 10.0
                        )
                    }
                }
                .overlay {
                    NPVideoControlsOverlay { controls in
                        HStack(alignment: .top) {
                            if mediaPlayer.supportsVideoPictureInPicture {
                                NPVideoOverlayButton(
                                    systemImage: "pip.enter",
                                    accessibilityLabel: String(localized: "NowPlaying.PictureInPicture")
                                ) {
                                    controls.hide()
                                    mediaPlayer.startVideoPictureInPicture()
                                }
                            }
                            Spacer(minLength: 0.0)
                            NPSubtitleOverlayButton(
                                size: .regular,
                                controls: controls,
                                onOpenEditor: onEditSubtitles.map { openEditor in
                                    {
                                        controls.hide()
                                        openEditor()
                                    }
                                }
                            )
                            NPVideoOverlayButton(
                                systemImage: "arrow.up.left.and.arrow.down.right",
                                accessibilityLabel: String(localized: "NowPlaying.EnterFullScreen")
                            ) {
                                controls.hide()
                                Self.setVideoFullScreen(true, $isVideoFullScreen, mediaPlayer: mediaPlayer)
                            }
                        }
                        .frame(maxHeight: .infinity, alignment: .top)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16.0))
                .overlay(
                    RoundedRectangle(cornerRadius: 16.0)
                        .stroke(.primary, lineWidth: 1/3)
                        .opacity(0.3)
                )
                .animation(.default.speed(2), value: mediaPlayer.videoAspectRatio)
            } else if showsLyrics, mediaPlayer.currentlyPlayingFile()?.type == .audio {
                NPLyricsOverlay()
            } else {
                NPArtworkCard(albumArt: albumArt, isShowingVisualizer: $showsVisualizer)
            }
        }
        .aspectRatio(artworkAspectRatio, contentMode: .fit)
        .shadow(color: .black.opacity(0.1), radius: 10.0)
        .transition(.slide.animation(.default))
    }

    /// The artwork, with the mix volume slider beside it in mixed mode.
    var artworkWithMixVolume: some View {
        artwork
            .padding(.trailing, mixVolumeWidth)
            .overlay(alignment: .trailing) {
                let mixed = mediaPlayer.playbackMode == .mixed
                NPMixVolumeSlider()
                    .opacity(mixed ? 1 : 0)
                    .offset(x: mixed || reduceMotion ? 0 : NPMixVolumeSlider.width + 12)
                    .allowsHitTesting(mixed)
                    .accessibilityHidden(!mixed)
            }
    }

    /// Room taken beside the artwork by the mix volume slider.
    var mixVolumeWidth: CGFloat {
        mediaPlayer.playbackMode == .mixed ? NPMixVolumeSlider.width + 12.0 : 0.0
    }

    /// The artwork's shape: square, or the video's own shape so it isn't boxed in with empty space around it.
    var artworkAspectRatio: CGFloat {
        guard mediaPlayer.isCurrentlyPlayingVideo(),
              let aspectRatio = mediaPlayer.videoAspectRatio, aspectRatio > 0 else { return 1.0 }
        return aspectRatio
    }

    /// The artwork's size when laid out beside the other controls, as large as fits in a square of the given size.
    func artworkFrame(fitting size: CGFloat) -> CGSize {
        let aspectRatio = artworkAspectRatio
        return aspectRatio >= 1.0 ?
            CGSize(width: size, height: size / aspectRatio) :
            CGSize(width: size * aspectRatio, height: size)
    }

    /// Shows or hides the full screen video without the system's slide up, as it animates out of the video itself.
    /// The video view moves between the two in the same update, so playback carries on uninterrupted.
    static func setVideoFullScreen(_ isFullScreen: Bool, _ isVideoFullScreen: Binding<Bool>,
                                   mediaPlayer: MediaPlayerManager) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            isVideoFullScreen.wrappedValue = isFullScreen
            mediaPlayer.isVideoFullScreen = isFullScreen
        }
    }

    var seekBar: some View {
        MusicProgressSlider(value: $currentDuration,
                            inRange: .zero...totalDuration,
                            activeFillColor: .primary,
                            fillColor: .primary.opacity(0.5),
                            emptyColor: .secondary.opacity(0.5),
                            height: 24) { isEditing in
                                isSeekbarSeeking = isEditing
                                if !isSeekbarSeeking {
                                    mediaPlayer.seekTo(currentDuration)
                                }
                            }
        .frame(maxWidth: .infinity, minHeight: 32)
    }

    var playbackControls: some View {
        let skipsByInterval = mediaPlayer.skipsByInterval()
        return HStack(alignment: .center, spacing: 10.0) {
            // Both sides are the same width, so the transport buttons stay centered
            HStack(alignment: .center, spacing: 10.0) {
                DevicePickerView()
                    .frame(width: 24.0, height: 24.0)
            }
            .frame(width: Self.sideControlsWidth, alignment: .leading)
            Spacer()
            HStack(alignment: .center, spacing: 20.0) {
                // Holding the previous and next buttons rewinds and fast forwards instead
                NPTransportButton(image: skipsByInterval ? Image(systemName: "gobackward.15") : Image("Back"),
                                  scrubDirection: .backward) {
                    if mediaPlayer.skipsByInterval() {
                        mediaPlayer.skipBackward()
                        return
                    }
                    guard mediaPlayer.canGoToPreviousTrack() else { return }
                    withAnimation(.default.speed(2)) {
                        mediaPlayer.backToPreviousTrack()
                        currentDuration = .zero
                        totalDuration = .zero
                    }
                }
                .foregroundStyle(.primary)
                .accessibilityLabel(skipsByInterval ? "NowPlaying.SkipBackward" : "NowPlaying.PreviousTrack")
                .disabled(!canUseTransportButton(canChangeTrack: mediaPlayer.canGoToPreviousTrack()))
                .clipShape(Circle())
                Button {
                    if mediaPlayer.isPaused {
                        mediaPlayer.play()
                    } else {
                        mediaPlayer.pause()
                    }
                } label: {
                    Image(mediaPlayer.isPaused ? "Play" : "Pause")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 32.0, height: 32.0)
                        .padding(10.0)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .foregroundStyle(.primary)
                NPTransportButton(image: skipsByInterval ? Image(systemName: "goforward.15") : Image("Next"),
                                  scrubDirection: .forward) {
                    if mediaPlayer.skipsByInterval() {
                        mediaPlayer.skipForward()
                        return
                    }
                    guard mediaPlayer.canGoToNextTrack() else { return }
                    withAnimation(.default.speed(2)) {
                        mediaPlayer.skipToNextTrack()
                    }
                }
                .foregroundStyle(.primary)
                .accessibilityLabel(skipsByInterval ? "NowPlaying.SkipForward" : "NowPlaying.NextTrack")
                .disabled(!canUseTransportButton(canChangeTrack: mediaPlayer.canGoToNextTrack()))
                .clipShape(Circle())
            }
            Spacer()
            NPAdditionalControlsToggle(isExpanded: $isAdditionalControlsExpanded)
                .frame(width: Self.sideControlsWidth, alignment: .trailing)
        }
        .disabled(!mediaPlayer.canStartPlayback())
        .buttonStyle(.plain)
    }

    /// Room for the 24 point control on each side.
    static let sideControlsWidth: CGFloat = 24.0

    /// Whether a previous or next button does anything: it can always seek while held, and when tapped it
    /// skips within the file or changes tracks.
    func canUseTransportButton(canChangeTrack: Bool) -> Bool {
        guard mediaPlayer.isPlaybackActive else { return false }
        return mediaPlayer.supportsSeeking() || (!mediaPlayer.skipsByInterval() && canChangeTrack)
    }

    var trackDetails: some View {
        VStack(alignment: .leading, spacing: 8.0) {
            MarqueeText(text: mediaPlayer.currentlyPlayingAlbumName() ?? "-",
                        font: UIFont.preferredFont(forTextStyle: .caption1),
                        leftFade: 16, rightFade: 16, startDelay: 1.5)
            MarqueeText(text: mediaPlayer.currentlyPlayingTitle() ??
                        NSLocalizedString("Shared.NoFilePlaying", comment: ""),
                        font: UIFont.preferredFont(forTextStyle: .headline),
                        leftFade: 16, rightFade: 16, startDelay: 1.5)
            MarqueeText(text: mediaPlayer.currentlyPlayingArtistName() ?? "-",
                        font: UIFont.preferredFont(forTextStyle: .body),
                        leftFade: 16, rightFade: 16, startDelay: 1.5)
            .opacity(0.5)
        }
    }
}

struct DevicePickerView: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        return AVRoutePickerView()
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        // Not implemented
    }
}
