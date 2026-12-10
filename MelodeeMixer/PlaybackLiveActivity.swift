import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

struct PlaybackLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PlaybackActivityAttributes.self) { context in
            HStack(spacing: 12.0) {
                PlaybackArtwork(data: context.state.artwork, cornerRadius: 10.0)
                    .frame(width: 56.0, height: 56.0)
                PlaybackDetails(state: context.state)
                    .frame(maxWidth: .infinity, alignment: .leading)
                PlaybackButtons(state: context.state, spacing: 14.0)
            }
            .padding(14.0)
            .activityBackgroundTint(Color.black.opacity(0.35))
            .activitySystemActionForegroundColor(.white)
            .foregroundStyle(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    PlaybackArtwork(data: context.state.artwork, cornerRadius: 10.0)
                        .frame(width: 52.0, height: 52.0)
                        .padding(.leading, 4.0)
                }
                DynamicIslandExpandedRegion(.center) {
                    PlaybackDetails(state: context.state)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    PlaybackButtons(state: context.state, spacing: 36.0)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 4.0)
                }
            } compactLeading: {
                CompactArtwork(data: context.state.artwork)
            } compactTrailing: {
                Button(intent: TogglePlaybackIntent()) {
                    Image(systemName: context.state.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 14.0, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                        // The same size as the artwork, so both sit the same distance from the island's edges
                        .frame(idealWidth: CompactArtwork.size, maxWidth: CompactArtwork.size,
                               idealHeight: CompactArtwork.size, maxHeight: CompactArtwork.size)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(context.state.isPaused ? "PlaybackActivity.Play" : "PlaybackActivity.Pause")
            } minimal: {
                CompactArtwork(data: context.state.artwork)
            }
            .keylineTint(.white)
        }
    }
}

/// The artwork in the collapsed island, which shrinks to the room the island gives it instead of being cropped.
private struct CompactArtwork: View {

    var data: Data?

    static let size: CGFloat = 24.0

    var body: some View {
        PlaybackArtwork(data: data, cornerRadius: 6.0)
            .aspectRatio(1.0, contentMode: .fit)
            .frame(idealWidth: Self.size, maxWidth: Self.size, idealHeight: Self.size, maxHeight: Self.size)
    }
}

private struct PlaybackArtwork: View {

    var data: Data?
    var cornerRadius: CGFloat

    var body: some View {
        Group {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            } else {
                ZStack {
                    Color.gray.opacity(0.4)
                    Image(systemName: "music.note")
                        .foregroundStyle(.white.opacity(0.8))
                }
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            }
        }
        .accessibilityHidden(true)
    }
}

private struct PlaybackDetails: View {

    var state: PlaybackActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 2.0) {
            Text(state.title)
                .font(.headline)
                .lineLimit(1)
            if !state.subtitle.isEmpty {
                Text(state.subtitle)
                    .font(.subheadline)
                    .opacity(0.7)
                    .lineLimit(1)
            }
        }
    }
}

private struct PlaybackButtons: View {

    var state: PlaybackActivityAttributes.ContentState
    var spacing: CGFloat

    var body: some View {
        HStack(spacing: spacing) {
            Button(intent: PlaybackBackIntent()) {
                Image(systemName: state.skipsByInterval ? "gobackward.15" : "backward.fill")
                    .font(.title3)
            }
            .disabled(!state.canGoBack)
            .accessibilityLabel(state.skipsByInterval ? "PlaybackActivity.SkipBackward" : "PlaybackActivity.Previous")
            Button(intent: TogglePlaybackIntent()) {
                Image(systemName: state.isPaused ? "play.fill" : "pause.fill")
                    .font(.title)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 32.0)
            }
            .accessibilityLabel(state.isPaused ? "PlaybackActivity.Play" : "PlaybackActivity.Pause")
            Button(intent: PlaybackForwardIntent()) {
                Image(systemName: state.skipsByInterval ? "goforward.15" : "forward.fill")
                    .font(.title3)
            }
            .disabled(!state.canGoForward)
            .accessibilityLabel(state.skipsByInterval ? "PlaybackActivity.SkipForward" : "PlaybackActivity.Next")
        }
        .buttonStyle(.plain)
    }
}
