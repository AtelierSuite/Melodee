import SwiftUI

/// The songs under a folder, as list sections with checkmarks for choosing which are in a playlist.
struct PlaylistSongPicker: View {

    var allAudioFiles: [FSFile]
    @Binding var selectedPaths: Set<String>
    var isLoading: Bool
    var scopeRootURL: URL

    var body: some View {
        if isLoading {
            Section {
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
                .listRowBackground(Color.clear)
            }
        } else if allAudioFiles.isEmpty {
            Section {
                ContentUnavailableView {
                    Label("Playlists.NoAudioFiles.Title", systemImage: "music.note")
                } description: {
                    Text("Playlists.NoAudioFiles.Description")
                }
                .listRowSeparator(.hidden, edges: .all)
                .listRowBackground(Color.clear)
            }
        } else {
            Section {
                Button {
                    if selectedPaths.count == allAudioFiles.count {
                        selectedPaths.removeAll()
                    } else {
                        selectedPaths = Set(allAudioFiles.map(\.path))
                    }
                } label: {
                    HStack {
                        Image(systemName: selectedPaths.count == allAudioFiles.count
                              ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selectedPaths.count == allAudioFiles.count
                                             ? .accent : .secondary)
                            .imageScale(.large)
                        Text("Playlists.SelectAll")
                            .foregroundStyle(.primary)
                        Spacer()
                        Text("\(selectedPaths.count)/\(allAudioFiles.count)")
                            .foregroundStyle(.secondary)
                            .font(.subheadline)
                    }
                }
                .listRowBackground(Color.clear)

                ForEach(allAudioFiles, id: \.path) { file in
                    Button {
                        toggleSelection(file)
                    } label: {
                        HStack(spacing: 12.0) {
                            Image(systemName: selectedPaths.contains(file.path)
                                  ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selectedPaths.contains(file.path)
                                                 ? .accent : .secondary)
                                .imageScale(.large)
                            VStack(alignment: .leading, spacing: 2.0) {
                                Text(file.name)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(relativeDisplayPath(for: file))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                    }
                    .listRowBackground(Color.clear)
                }
            } header: {
                Text("Playlists.Songs")
            }
        }
    }

    /// Display path relative to scope root (e.g. "subfolder/song.mp3")
    func relativeDisplayPath(for file: FSFile) -> String {
        let filePath = file.path
        let rootPath = scopeRootURL.path(percentEncoded: false)
        if filePath.hasPrefix(rootPath) {
            var relative = String(filePath.dropFirst(rootPath.count))
            if relative.hasPrefix("/") {
                relative = String(relative.dropFirst())
            }
            return relative
        }
        return "\(file.name).\(file.extension)"
    }

    func toggleSelection(_ file: FSFile) {
        if selectedPaths.contains(file.path) {
            selectedPaths.remove(file.path)
        } else {
            selectedPaths.insert(file.path)
        }
    }

    static func audioFiles(in url: URL, using fileManager: FilesystemManager) -> [FSFile] {
        var audioFiles: [FSFile] = []
        collectAudioFiles(from: fileManager.files(in: url), into: &audioFiles)
        return audioFiles.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private static func collectAudioFiles(from objects: [any FilesystemObject], into result: inout [FSFile]) {
        for object in objects {
            if let file = object as? FSFile, file.type == .audio {
                result.append(file)
            } else if let directory = object as? FSDirectory {
                collectAudioFiles(from: directory.files, into: &result)
            }
        }
    }
}
