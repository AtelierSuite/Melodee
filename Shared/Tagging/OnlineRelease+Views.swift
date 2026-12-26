import PreludeLookup
import SwiftUI

extension OnlineRelease {

    var subtitle: String {
        var parts: [String] = []
        if let year = year {
            parts.append(year)
        }
        if let trackCount = trackCount {
            parts.append(String(localized: "OnlineLookup.TrackCount \(trackCount)"))
        }
        parts.append(contentsOf: details)
        parts.append(source.name)
        return parts.joined(separator: " · ")
    }
}

/// Album art loaded from an online source, with the generic album art while it loads or if it's missing.
struct OnlineArtwork: View {

    var url: URL?

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image
                    .resizable()
                    .scaledToFill()
            } else {
                Image("Album.Generic")
                    .resizable()
                    .scaledToFill()
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6.0))
        .overlay {
            RoundedRectangle(cornerRadius: 6.0)
                .stroke(.primary.opacity(0.1), lineWidth: 0.5)
        }
        .accessibilityHidden(true)
    }
}
