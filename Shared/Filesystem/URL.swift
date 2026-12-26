import Foundation

extension URL {
    /// When the item arrived in its folder, or when it was created on volumes that don't record that.
    /// Files evicted from iCloud may only exist as a `.icloud` placeholder, so that is checked too.
    var dateAdded: Date? {
        let placeholderURL = deletingLastPathComponent().appending(path: ".\(lastPathComponent).icloud")
        for url in [self, placeholderURL] {
            if let values = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey]),
               let date = values.addedToDirectoryDate ?? values.creationDate {
                return date
            }
        }
        return nil
    }
}
