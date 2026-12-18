import SwiftUI

struct OnboardingView: View {

    @State private var feature: OnboardingFeature = .music
    var onFinish: () -> Void

    private var isLast: Bool { feature == OnboardingFeature.allCases.last }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0.0) {
                GlassEffectContainer(spacing: 4.0) {
                    VStack(spacing: 12.0) {
                        OnboardingTrail(current: feature)
                        OnboardingStage(feature: feature)
                    }
                }
                OnboardingText(feature: feature)
                    .padding(.top, 28.0)
            }
            .padding(.horizontal, 24.0)
            .padding(.top, 16.0)
            .padding(.bottom, 24.0)
            .frame(maxWidth: 560.0)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaBar(edge: .bottom, spacing: 0.0) {
            OnboardingButton(
                title: String(localized: isLast ? "Onboarding.GetStarted" : "Onboarding.Continue"),
                action: advance
            )
            .frame(maxWidth: 560.0)
            .padding(24.0)
        }
        .background { OnboardingBackground(feature: feature) }
        .interactiveDismissDisabled()
        .presentationDragIndicator(.hidden)
    }

    private func advance() {
        let features = OnboardingFeature.allCases
        guard let index = features.firstIndex(of: feature), index + 1 < features.count else {
            return onFinish()
        }
        feature = features[index + 1]
    }
}
