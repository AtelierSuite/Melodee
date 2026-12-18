import CryptoKit
import Foundation

/// Only use actual music tags. Now Playing's filename and folder fallbacks may be private.
nonisolated struct LyricsQuery: Sendable {
    let url: URL
    let appID: String?

    init?(title: String?, artist: String?, album: String?, duration: Double?,
          appID: String? = Bundle.main.object(forInfoDictionaryKey: "LRCLIBAppID") as? String) {
        let clientID = appID.flatMap { $0.isEmpty || $0.hasPrefix("$(") ? nil : $0 }
        #if os(iOS)
        guard clientID != nil else { return nil }
        #endif
        guard let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty,
              let artist = artist?.trimmingCharacters(in: .whitespacesAndNewlines), !artist.isEmpty else { return nil }
        var items = [URLQueryItem(name: "track_name", value: title),
                     URLQueryItem(name: "artist_name", value: artist)]
        if let album, !album.isEmpty { items.append(URLQueryItem(name: "album_name", value: album)) }
        if let duration, duration.isFinite, duration > 0 {
            items.append(URLQueryItem(name: "duration", value: String(format: "%.0f", duration)))
        }
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        components.queryItems = items
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = components.url else { return nil }
        self.url = url
        self.appID = clientID
    }

    var request: URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        request.setValue("Melodee/\(version) (https://github.com/AtelierSuite/Melodee)", forHTTPHeaderField: "User-Agent")
        request.setValue(appID, forHTTPHeaderField: "Lrclib-App-Id")
        return request
    }

    var cacheURL: URL {
        let hash = SHA256.hash(data: Data(url.absoluteString.utf8)).map { String(format: "%02x", $0) }.joined()
        return URL.cachesDirectory.appending(path: "LRCLIB/\(hash).json")
    }
}

actor LRCLIB {
    static let shared = LRCLIB()
    private let session: URLSession
    private var retryAfter = Date.distantPast

    init(session: URLSession = URLSession(configuration: .ephemeral)) {
        self.session = session
    }

    nonisolated struct Entry: Codable, Sendable {
        let lyrics: String?
        var date = Date()

        var valid: Bool {
            Date().timeIntervalSince(date) < (lyrics == nil ? 1 : 30) * 86400
        }
    }

    private nonisolated struct Record: Decodable {
        let instrumental: Bool
        let syncedLyrics: String?
        let plainLyrics: String?
    }

    func cached(_ query: LyricsQuery) -> Entry? {
        guard let data = try? Data(contentsOf: query.cacheURL),
              let entry = try? JSONDecoder().decode(Entry.self, from: data), entry.valid else { return nil }
        return entry
    }

    func lookup(_ query: LyricsQuery) async throws -> Entry {
        guard retryAfter <= Date() else { throw URLError(.resourceUnavailable) }
        let (data, response) = try await session.data(for: query.request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        let entry: Entry
        switch http.statusCode {
        case 200:
            let record = try JSONDecoder().decode(Record.self, from: data)
            let text = [record.syncedLyrics, record.plainLyrics]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            guard record.instrumental || text != nil else { throw URLError(.cannotParseResponse) }
            entry = Entry(lyrics: record.instrumental ? nil : text)
        case 404:
            entry = Entry(lyrics: nil)
        case 429, 503:
            let seconds = http.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init) ?? 60
            retryAfter = Date().addingTimeInterval(seconds)
            throw URLError(.resourceUnavailable)
        default:
            throw URLError(.badServerResponse)
        }
        // A failed cache write must not discard a successful lookup.
        let url = query.cacheURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(entry).write(to: url, options: .atomic)
        return entry
    }
}
