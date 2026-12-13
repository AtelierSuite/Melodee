import AppIntents
import SwiftUI

extension View {
    @ViewBuilder
    func melodeeOnscreenMediaFile(_ file: FSFile?) -> some View {
        if #available(iOS 27.3, visionOS 27.3, *), let file, file.isPlayableMedia() {
            let id = SiriLibraryStore.shared.stableID(forPath: file.path)
            self.userActivity("com.tsubuzaki.Melodee.viewMediaFile", element: id) { entityID, activity in
                activity.title = file.name
                activity.appEntityIdentifier = EntityIdentifier(for: MediaFileEntity.self, identifier: entityID)
            }
        } else {
            self
        }
    }

    @ViewBuilder
    func melodeeOnscreenFolder(_ url: URL?) -> some View {
        if #available(iOS 27.3, visionOS 27.3, *), let url {
            let id = SiriLibraryStore.shared.stableID(forPath: url.path(percentEncoded: false))
            self.userActivity("com.tsubuzaki.Melodee.viewFolder", element: id) { entityID, activity in
                activity.title = SiriLibraryStore.shared.folderDisplayName(for: url)
                activity.appEntityIdentifier = EntityIdentifier(for: LibraryFolderEntity.self, identifier: entityID)
            }
        } else {
            self
        }
    }

    @ViewBuilder
    func melodeeOnscreenPlaylist(_ file: FSFile) -> some View {
        if #available(iOS 27.3, visionOS 27.3, *) {
            let id = SiriLibraryStore.shared.stableID(forPath: file.path)
            self.userActivity("com.tsubuzaki.Melodee.viewPlaylist", element: id) { entityID, activity in
                activity.title = file.name
                activity.appEntityIdentifier = EntityIdentifier(for: PlaylistEntity.self, identifier: entityID)
            }
        } else {
            self
        }
    }
}
