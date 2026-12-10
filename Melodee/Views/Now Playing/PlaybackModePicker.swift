import SwiftUI

/// Chooses whether playback takes over audio or mixes with other apps' audio, and where mixed playback's
/// controls are shown, for use in menus.
struct PlaybackModePicker: View {

    @Environment(MediaPlayerManager.self) var mediaPlayer

    var body: some View {
        @Bindable var mediaPlayer = mediaPlayer
        Menu {
            Picker(selection: $mediaPlayer.playbackMode.animation(.spring(duration: 0.45, bounce: 0.2))) {
                Label("PlaybackMode.Exclusive", systemImage: "speaker.wave.2")
                    .tag(PlaybackMode.exclusive)
                Label("PlaybackMode.Mixed", systemImage: "square.stack.3d.up")
                    .tag(PlaybackMode.mixed)
            } label: {
                EmptyView()
            }
            .pickerStyle(.inline)
            .labelsVisibility(.visible)
            Section {
                Toggle("PlaybackMode.LiveActivityControls", systemImage: "platter.filled.top.iphone",
                       isOn: $mediaPlayer.usesLiveActivityControls)
                    .disabled(mediaPlayer.playbackMode != .mixed)
            }
        } label: {
            Label("PlaybackMode.Title", systemImage: "square.stack.3d.up")
        }
    }
}
