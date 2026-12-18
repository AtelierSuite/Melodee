import SwiftUI

/// The Now Playing artwork, which flips over when tapped to reveal the visualizer on its back,
/// and changes tracks when swiped.
struct NPArtworkCard: View {

    @Environment(\.accessibilityReduceMotion) var reduceMotion

    var albumArt: Image

    @Binding var isShowingVisualizer: Bool
    @State private var isChoosingStyle = false

    var body: some View {
        // Keep the visualizer independent of the cover's aspect ratio.
        Color.clear
            .overlay {
                albumArt
                    .resizable()
                    .scaledToFit()
                    .modifier(CardFace())
                    .modifier(FlipRotation(angle: isShowingVisualizer ? 180.0 : 0.0,
                                           isBack: false,
                                           isFlat: reduceMotion))
                    .accessibilityHidden(true)
            }
            .overlay {
                NPVisualizer(isFaceUp: isShowingVisualizer, isChoosingStyle: $isChoosingStyle)
                    .modifier(FlipRotation(angle: isShowingVisualizer ? 180.0 : 0.0,
                                           isBack: true,
                                           isFlat: reduceMotion))
                    .accessibilityHidden(!isShowingVisualizer)
            }
            .background {
                if !isShowingVisualizer {
                    Color.clear
                        .contentShape(Rectangle())
                        .accessibilityElement()
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel(Text("NowPlaying.ShowVisualizer"))
                        .accessibilityAction { showVisualizer() }
                        .onTapGesture { showVisualizer() }
                }
            }
            .onChange(of: isShowingVisualizer) { _, visible in
                if !visible { isChoosingStyle = false }
            }
            .sensoryFeedback(.impact(weight: .light), trigger: isShowingVisualizer)
            // The style picker scrolls sideways, so swiping between tracks waits until it's closed
            .modifier(NPTrackSwipe(isEnabled: !isChoosingStyle, isShielding: isChoosingStyle))
            .accessibilityElement(children: .contain)
    }

    private func showVisualizer() {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.25) : .spring(duration: 0.6, bounce: 0.25)) {
            isShowingVisualizer = true
        }
    }
}

/// Rounds a face of the card and outlines it like the rest of the Now Playing artwork.
private struct CardFace: ViewModifier {
    func body(content: Content) -> some View {
        content
            .clipShape(RoundedRectangle(cornerRadius: 16.0))
            .overlay(
                RoundedRectangle(cornerRadius: 16.0)
                    .stroke(.primary, lineWidth: 1/3)
                    .opacity(0.3)
            )
    }
}

/// Turns one face of the card about its vertical axis, showing it only while it faces the user.
///
/// The angle is animated directly, so each face can be swapped in exactly when the card is edge on.
private struct FlipRotation: ViewModifier, Animatable {

    /// 0 when the front faces the user, and 180 when the back does.
    var angle: Double
    let isBack: Bool
    /// Crossfades the faces instead of turning them, for Reduce Motion.
    let isFlat: Bool

    nonisolated var animatableData: Double {
        get { angle }
        set { angle = newValue }
    }

    func body(content: Content) -> some View {
        let progress = min(max(angle / 180.0, 0.0), 1.0)
        if isFlat {
            content
                .opacity(isBack ? progress : 1.0 - progress)
                // Only the visualizer has controls, and only while it's showing
                .allowsHitTesting(isBack && progress > 0.5)
        } else {
            let isVisible = isBack ? angle >= 90.0 : angle < 90.0
            // Lift the card a little towards the user as it turns
            let lift = 1.0 + 0.08 * sin(progress * .pi)
            content
                .rotation3DEffect(.degrees(isBack ? angle - 180.0 : angle),
                                  axis: (x: 0.0, y: 1.0, z: 0.0),
                                  perspective: 0.4)
                .scaleEffect(lift)
                .opacity(isVisible ? 1.0 : 0.0)
                // Only the visualizer has controls, and only while it's showing
                .allowsHitTesting(isBack && isVisible)
        }
    }
}
