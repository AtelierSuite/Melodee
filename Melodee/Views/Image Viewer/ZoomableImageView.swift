import Foundation
import SwiftUI
import VisionKit
import Zoomy

struct ZoomableImageView: UIViewControllerRepresentable {

    static let analyzer = ImageAnalyzer()

    let imagePath: String

    func makeUIViewController(context: Context) -> UIViewController {
        let viewController = UIViewController()
        let uiImage = UIImage(contentsOfFile: imagePath)
        let imageView = UIImageView(image: uiImage)
        if let uiImage = uiImage, let view = viewController.view {
            imageView.contentMode = .scaleAspectFit
            view.addSubview(imageView)
            imageView.translatesAutoresizingMaskIntoConstraints = false
            imageView.pinEdges(to: view)
            viewController.addZoombehavior(for: imageView, settings: .noZoomCancellingSettings)
            Task {
                do {
                    let analyzerConfig = ImageAnalyzer.Configuration([.text, .machineReadableCode])
                    let interaction = ImageAnalysisInteraction()
                    let analysis = try await ZoomableImageView.analyzer
                        .analyze(uiImage, configuration: analyzerConfig)
                    imageView.addInteraction(interaction)
                    interaction.analysis = analysis
                    interaction.preferredInteractionTypes = .automatic
                } catch {
                    debugPrint(error.localizedDescription)
                }
            }
        }
        return viewController
    }

    func updateUIViewController(_ viewController: UIViewController, context: Context) { }
}
