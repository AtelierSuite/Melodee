import SwiftUI

/// A vertical slider beside the artwork that sets how loud playback is against other apps' audio in mixed mode.
struct NPMixVolumeSlider: View {

    @Environment(MediaPlayerManager.self) var mediaPlayer

    @State private var isDragging: Bool = false
    @State private var dragStartVolume: Float?

    static let width: CGFloat = 36.0
    private static let step: Float = 0.1

    var body: some View {
        VStack(spacing: 10.0) {
            Image(systemName: "speaker.wave.3.fill")
                .font(.caption)
            GeometryReader { proxy in
                let height = proxy.size.height
                ZStack(alignment: .bottom) {
                    Capsule()
                        .fill(.primary.opacity(0.15))
                    Capsule()
                        .fill(.primary)
                        .frame(height: max(Self.width - 20.0, height * CGFloat(mediaPlayer.mixVolume)))
                        .opacity(mediaPlayer.mixVolume > 0 ? 1.0 : 0.0)
                }
                .frame(width: isDragging ? 16.0 : 12.0)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0.0)
                        .onChanged { value in
                            if dragStartVolume == nil {
                                dragStartVolume = mediaPlayer.mixVolume
                                withAnimation(.spring(duration: 0.25)) { isDragging = true }
                            }
                            let change = Float(-value.translation.height / max(height, 1.0))
                            mediaPlayer.mixVolume = min(max((dragStartVolume ?? 0.0) + change, 0.0), 1.0)
                        }
                        .onEnded { _ in
                            dragStartVolume = nil
                            withAnimation(.spring(duration: 0.25)) { isDragging = false }
                        }
                )
            }
            Image(systemName: "speaker.fill")
                .font(.caption)
        }
        .foregroundStyle(.primary)
        .padding(.vertical, 12.0)
        .frame(width: Self.width)
        .glassEffect(.regular, in: Capsule())
        .sensoryFeedback(.selection, trigger: mediaPlayer.mixVolume == 0.0 || mediaPlayer.mixVolume == 1.0)
        .accessibilityElement()
        .accessibilityLabel("NowPlaying.MixVolume")
        .accessibilityValue(Text(Double(mediaPlayer.mixVolume), format: .percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: mediaPlayer.mixVolume = min(mediaPlayer.mixVolume + Self.step, 1.0)
            case .decrement: mediaPlayer.mixVolume = max(mediaPlayer.mixVolume - Self.step, 0.0)
            @unknown default: break
            }
        }
    }
}
