import Prelude
import SwiftUI
import Videoglot

@MainActor
@Observable
final class AudioLyrics {
    private(set) var document: TimedTextDocument?
    private(set) var isLoading = false
    private var path: String?
    private var revision: UUID?
    private var task: Task<Void, Never>?

    func load(_ path: String?, revision: UUID? = nil, force: Bool = false) {
        guard force || self.path != path || self.revision != revision else { return }
        self.path = path
        self.revision = revision
        task?.cancel()
        document = nil
        isLoading = path != nil
        guard let path else { return }
        task = Task {
            let url = URL(filePath: path)
            let sidecar = await Task.detached(priority: .utility) {
                TimedTextCodec.lyricsSidecar(for: url)
            }.value
            guard !Task.isCancelled else { return }
            var result = sidecar
            if result == nil {
                result = await EmbeddedLyrics.document(for: url)
            }
            guard !Task.isCancelled else { return }
            document = result
            isLoading = false
        }
    }
}

nonisolated enum EmbeddedLyrics {
    static func document(for url: URL) async -> TimedTextDocument? {
        await read(from: url).map(TimedTextCodec.parseEmbeddedLyrics)
    }

    static func read(from url: URL) async -> String? {
        let tagLibLyrics: String? = await Task.detached(priority: .userInitiated) {
            let path = url.path(percentEncoded: false)
            guard TagLibFile.supportedExtensions().contains(url.pathExtension.lowercased()),
                  let tagFile = TagLibFile(path: path),
                  let values = tagFile.properties["LYRICS"] else {
                return nil
            }
            let joined = values.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            return joined.isEmpty ? nil : joined
        }.value
        if let tagLibLyrics {
            return tagLibLyrics
        }
        return await Videoglot.extractEmbeddedLyrics(from: url)
    }
}

struct AudioLyricsView: View {
    let lyrics: AudioLyrics
    let currentTime: () -> TimeInterval
    let seek: (TimeInterval) -> Void
    var horizontalInset: CGFloat = 24
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if lyrics.isLoading {
            ProgressView()
        } else if let document = lyrics.document, document.hasTimedCues {
            ScrollViewReader { proxy in
                TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                    let time = currentTime()
                    let active = document.activeCues(at: time).map(\.id)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 18) {
                            ForEach(document.cues) { cue in
                                Button {
                                    seek(cue.startTime)
                                } label: {
                                    Text(cue.text)
                                        .font(.title2.bold())
                                        .multilineTextAlignment(.leading)
                                        .foregroundStyle(active.contains(cue.id) ? Color.primary : Color.secondary)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(active.contains(cue.id) ? .isSelected : [])
                                .id(cue.id)
                            }
                        }
                        .padding(.vertical, 24)
                        .padding(.horizontal, horizontalInset)
                    }
                    .scrollIndicators(.hidden)
                    .onChange(of: active.first ?? document.currentCue(at: time)?.id ?? document.cues.first?.id,
                              initial: true) { previous, id in
                        guard let id else { return }
                        withAnimation(reduceMotion || previous == nil ? nil : .easeOut(duration: 0.3)) {
                            proxy.scrollTo(id, anchor: .center)
                        }
                    }
                }
            }
        } else if let text = lyrics.document?.unsyncedText {
            ScrollView {
                Text(text)
                    .font(.title3)
                    .lineSpacing(6)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 24)
                    .padding(.horizontal, horizontalInset)
            }
            .scrollIndicators(.hidden)
        } else {
            ContentUnavailableView("NowPlaying.NoLyrics", systemImage: "quote.bubble")
        }
    }
}
