import SwiftUI

struct ManagePlaylistSheet: View {

    @Environment(\.dismiss) var dismiss

    var scopeRootURL: URL
    var playlistDirectoryURL: URL
    var fileManager: FilesystemManager
    var existingFiles: [PlaylistFile]
    var onSave: ([PlaylistFile]) throws -> Void

    @State var allAudioFiles: [FSFile] = []
    @State var selectedPaths: Set<String> = []
    @State var isLoading: Bool = true
    @State var errorText: String?

    var body: some View {
        NavigationStack {
            List {
                PlaylistSongPicker(allAudioFiles: allAudioFiles, selectedPaths: $selectedPaths,
                                   isLoading: isLoading, scopeRootURL: scopeRootURL)
            }
            .listStyle(.plain)
            .navigationTitle("Playlists.Manage")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm) {
                        saveChanges()
                    }
                }
            }
            .errorAlert($errorText)
            .onAppear {
                loadAllAudioFiles()
            }
        }
    }

    func loadAllAudioFiles() {
        allAudioFiles = PlaylistSongPicker.audioFiles(in: scopeRootURL, using: fileManager)
        let existingPaths = Set(existingFiles.map(normalizedPath))
        selectedPaths = Set(allAudioFiles.map(\.path).filter {
            existingPaths.contains(FilesystemManager.normalizedPath($0))
        })
        isLoading = false
    }

    func normalizedPath(for file: PlaylistFile) -> String {
        FilesystemManager.normalizedPath(
            playlistDirectoryURL.appendingPathComponent(file.relativePath).path(percentEncoded: false)
        )
    }

    /// Keeps the playlist's order and any entries the picker doesn't list, such as videos and missing files.
    func saveChanges() {
        let deselectedPaths = Set(allAudioFiles.map(\.path).filter { !selectedPaths.contains($0) }
            .map(FilesystemManager.normalizedPath))
        let existingPaths = Set(existingFiles.map(normalizedPath))
        let keptFiles = existingFiles.filter { !deselectedPaths.contains(normalizedPath(for: $0)) }
        let addedFiles = allAudioFiles.compactMap { file -> PlaylistFile? in
            guard selectedPaths.contains(file.path),
                  !existingPaths.contains(FilesystemManager.normalizedPath(file.path)),
                  let relativePath = PlaylistManager.relativePath(
                    from: playlistDirectoryURL,
                    to: URL(fileURLWithPath: file.path)
                  ) else { return nil }
            return PlaylistFile(relativePath: relativePath)
        }
        do {
            try onSave(keptFiles + addedFiles)
            dismiss()
        } catch {
            errorText = error.localizedDescription
        }
    }
}
