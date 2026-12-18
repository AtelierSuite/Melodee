import SwiftUI

struct NPLyricsOverlay: View {
    @Environment(MediaPlayerManager.self) private var player

    var body: some View {
        let pip = player.visualizerPictureInPicture
        VStack(spacing: 0) {
            if VisualizerPictureInPicture.isSupported,
               player.audioLyrics.document?.hasTimedCues == true || pip.isActive {
                Button {
                    pip.toggle(showLyrics: true)
                } label: {
                    Label("NowPlaying.PictureInPicture", systemImage: pip.isActive ? "pip.exit" : "pip.enter")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
            }

            AudioLyricsView(lyrics: player.audioLyrics, currentTime: {
                player.playbackTime()?.currentTime ?? 0
            }, seek: { player.seekTo($0) }, horizontalInset: 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .mask {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.09),
                    .init(color: .black, location: 0.91),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
        }
        .onAppear { player.loadAudioLyrics(force: !pip.isActive) }
        .onChange(of: player.currentlyPlayingID) { player.loadAudioLyrics() }
        .onChange(of: player.metadataRefreshTrigger) { player.loadAudioLyrics() }
    }
}
