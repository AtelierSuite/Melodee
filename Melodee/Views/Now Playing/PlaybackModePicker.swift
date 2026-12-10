import SwiftUI

/// Chooses whether playback takes over audio or mixes with other apps' audio, for use in menus.
struct PlaybackModePicker: View {

    @Environment(MediaPlayerManager.self) var mediaPlayer

    var body: some View {
        @Bindable var mediaPlayer = mediaPlayer
        Picker(selection: $mediaPlayer.playbackMode.animation(.spring(duration: 0.45, bounce: 0.2))) {
            Label("PlaybackMode.Exclusive", systemImage: "speaker.wave.2")
                .tag(PlaybackMode.exclusive)
            Label("PlaybackMode.Mixed", systemImage: "square.stack.3d.up")
                .tag(PlaybackMode.mixed)
        } label: {
            Label("PlaybackMode.Title", systemImage: "square.stack.3d.up")
        }
    }
}
