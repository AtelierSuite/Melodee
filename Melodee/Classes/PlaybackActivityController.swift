import ActivityKit
import UIKit

/// Starts, updates and ends the Live Activity that shows playback controls in mixed mode.
@MainActor
final class PlaybackActivityController {

    /// Called when a button in the Live Activity is tapped.
    var onAction: ((PlaybackActivityAction) -> Void)? {
        didSet {
            PlaybackActivityControls.perform = onAction
        }
    }

    private var activity: Activity<PlaybackActivityAttributes>?
    private var desiredState: PlaybackActivityAttributes.ContentState?
    private var sentState: PlaybackActivityAttributes.ContentState?
    private var artworkID: String = ""
    private var artworkData: Data?
    private var isRequesting: Bool = false

    // Live Activity updates are limited to 4 KB, so the artwork is sent as a small thumbnail
    private static let artworkByteLimit = 2200
    private static let artworkSizes: [CGFloat] = [72.0, 56.0, 40.0]

    init() {
        let activities = Activity<PlaybackActivityAttributes>.activities
        activity = activities.first
        for leftover in activities.dropFirst() {
            nonisolated(unsafe) let leftover = leftover
            Task { await leftover.end(nil, dismissalPolicy: .immediate) }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sync()
            }
        }
    }

    /// Shows the given state, or ends the Live Activity when there is none.
    func update(_ state: PlaybackActivityAttributes.ContentState?,
                artwork: UIImage? = nil, artworkID: String = "") {
        guard var state else {
            desiredState = nil
            sync()
            return
        }
        if artworkID != self.artworkID {
            self.artworkID = artworkID
            artworkData = artwork.flatMap(Self.thumbnailData(from:))
        }
        state.artwork = artworkData
        desiredState = state
        sync()
    }

    private func sync() {
        guard let desiredState else {
            sentState = nil
            if let activity {
                self.activity = nil
                nonisolated(unsafe) let activity = activity
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
            }
            return
        }
        if let activity, activity.activityState == .active || activity.activityState == .stale {
            guard desiredState != sentState else { return }
            sentState = desiredState
            nonisolated(unsafe) let activity = activity
            Task { await activity.update(ActivityContent(state: desiredState, staleDate: nil)) }
            return
        }
        // Live Activities can only be started while the app is open, so this waits until it's next opened
        guard !isRequesting,
              ActivityAuthorizationInfo().areActivitiesEnabled,
              UIApplication.shared.applicationState == .active else { return }
        isRequesting = true
        defer { isRequesting = false }
        do {
            activity = try Activity.request(attributes: PlaybackActivityAttributes(),
                                            content: ActivityContent(state: desiredState, staleDate: nil))
            sentState = desiredState
        } catch {
            debugPrint("Could not start the playback Live Activity: \(error.localizedDescription)")
        }
    }

    private static func thumbnailData(from image: UIImage) -> Data? {
        for size in artworkSizes {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: format)
            let thumbnail = renderer.image { _ in
                let scale = max(size / image.size.width, size / image.size.height)
                let drawSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                image.draw(in: CGRect(x: (size - drawSize.width) / 2.0, y: (size - drawSize.height) / 2.0,
                                      width: drawSize.width, height: drawSize.height))
            }
            if let data = thumbnail.jpegData(compressionQuality: 0.6), data.count <= artworkByteLimit {
                return data
            }
        }
        return nil
    }
}
