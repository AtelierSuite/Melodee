import Foundation
import PreludeLookup

enum LookupApplyResult {
    case applied
    case artworkFailed
    case someFilesFailed
}

extension OnlineReleaseDetail {

    /// Writes each match's track to its file. The other fields are still written if the album art can't be downloaded.
    func apply(_ fields: Set<LookupField>, to matches: [LookupMatch]) async -> LookupApplyResult {
        var albumArt: Data?
        var artworkFailed = false
        if fields.contains(.albumArt), let url = release.artworkURL {
            albumArt = try? await LookupSource.data(from: url)
            artworkFailed = albumArt == nil
        }
        let tracksByID = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
        let pairs = matches.compactMap { match in
            match.trackID.flatMap { tracksByID[$0] }.map { (match.path, $0) }
        }
        let allApplied = await Task.detached(priority: .userInitiated) { [albumArt] in
            pairs.map { path, track in
                FileLock.withLock(URL(filePath: path)) {
                    apply(track, fields: fields, albumArt: albumArt, toFileAt: path)
                }
            }
            .allSatisfy { $0 }
        }.value
        guard allApplied else { return .someFilesFailed }
        return artworkFailed ? .artworkFailed : .applied
    }
}
