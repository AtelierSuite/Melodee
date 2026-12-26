import SwiftUI

struct CreatePlaylistSheet: View {

    @Environment(\.dismiss) var dismiss

    var scopeRootURL: URL
    var saveDirectoryURL: URL
    var fileManager: FilesystemManager
    var onCreated: () -> Void

    @State var playlistName: String = ""
    @State var allAudioFiles: [FSFile] = []
    @State var selectedFiles: Set<String> = []
    @State var thumbnail: UIImage?
    @State var isLoading: Bool = true
    @State var errorText: String?
    @FocusState var isNameFieldFocused: Bool

    var body: some View {
        NavigationStack {
            List {
                // MARK: - Header
                Section {
                    VStack(spacing: 12.0) {
                        Group {
                            if let thumbnail {
                                Image(uiImage: thumbnail)
                                    .resizable()
                                    .scaledToFill()
                            } else {
                                Image("Album.Generic")
                                    .resizable()
                                    .scaledToFill()
                            }
                        }
                        .frame(width: 140.0, height: 140.0)
                        .clipShape(RoundedRectangle(cornerRadius: 12.0))
                        .shadow(radius: 4.0)

                        TextField("Playlists.PlaylistName", text: $playlistName)
                            .font(.title2.bold())
                            .multilineTextAlignment(.center)
                            .focused($isNameFieldFocused)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .padding(.vertical, 8.0)
                }

                // MARK: - Song list
                PlaylistSongPicker(allAudioFiles: allAudioFiles, selectedPaths: $selectedFiles,
                                   isLoading: isLoading, scopeRootURL: scopeRootURL)
            }
            .listStyle(.plain)
            .navigationTitle("Playlists.CreatePlaylist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        createPlaylist()
                    }
                    .disabled(playlistName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || selectedFiles.isEmpty)
                }
            }
            .errorAlert($errorText)
            .onAppear {
                isNameFieldFocused = true
            }
            .task {
                loadAllAudioFiles()
                await loadThumbnail()
            }
        }
    }

    func loadAllAudioFiles() {
        allAudioFiles = PlaylistSongPicker.audioFiles(in: scopeRootURL, using: fileManager)
        selectedFiles = Set(allAudioFiles.map(\.path))
        isLoading = false
    }

    func createPlaylist() {
        let trimmedName = playlistName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let selected = allAudioFiles.filter { selectedFiles.contains($0.path) }
        do {
            _ = try PlaylistManager.create(name: trimmedName, in: saveDirectoryURL, audioFiles: selected)
            onCreated()
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }

    func loadThumbnail() async {
        guard let firstAudio = allAudioFiles.first(where: { $0.isTaggableAudio() }),
              !firstAudio.isEvicted() else { return }
        thumbnail = await FileThumbnailLoader.thumbnail(for: firstAudio, size: 140.0)
    }
}
