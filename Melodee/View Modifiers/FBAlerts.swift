import SwiftUI

struct FileBrowserAlerts: ViewModifier {

    @Environment(FilesystemManager.self) var fileManager

    @Binding var state: FBState
    var refreshFiles: () -> Void
    var itemsDidMove: ([String: String]) -> Void

    func body(content: Content) -> some View {
        content
            .alert("Alert.RenameFile.Title", isPresented: $state.isRenamingFile, actions: {
                TextField("Shared.NewFileName", text: $state.newFileName)
                Button("Shared.Change") {
                    if let fileBeingRenamed = state.fileBeingRenamed {
                        perform {
                            itemsDidMove(try fileManager.rename(file: fileBeingRenamed, newName: state.newFileName))
                        }
                    }
                }
                .disabled(state.newFileName == "")
                Button("Shared.Cancel", role: .cancel) {
                    state.fileBeingRenamed = nil
                }
            })
            .alert("Alert.RenameDirectory.Title", isPresented: $state.isRenamingDirectory, actions: {
                TextField("Shared.NewDirectoryName", text: $state.newDirectoryName)
                Button("Shared.Change") {
                    if let directoryBeingRenamed = state.directoryBeingRenamed {
                        perform {
                            itemsDidMove(try fileManager.rename(directory: directoryBeingRenamed,
                                                                newName: state.newDirectoryName))
                        }
                    }
                }
                .disabled(state.newDirectoryName == "")
                Button("Shared.Cancel", role: .cancel) {
                    state.directoryBeingRenamed = nil
                }
            })
            .alert("Alert.Error.Title", isPresented: $state.isErrorAlertPresenting, actions: {
                Button("Shared.OK", role: .cancel) { }
            }, message: {
                Text(verbatim: state.errorText)
            })
            .alert("Alert.DeleteFile.Title", isPresented: $state.isDeletingFileOrDirectory, actions: {
                Button("Shared.Yes", role: .destructive) {
                    if let fileOrDirectoryBeingDeleted = state.fileOrDirectoryBeingDeleted {
                        perform {
                            try fileManager.delete(fileOrDirectoryBeingDeleted)
                        }
                    }
                }
                Button("Shared.No", role: .cancel) {
                    state.fileOrDirectoryBeingDeleted = nil
                }
            }, message: {
                Text(NSLocalizedString("Alert.DeleteFile.Text", comment: "")
                    .replacingOccurrences(of: "%1", with: state.fileOrDirectoryBeingDeleted?.name ?? ""))
            })
            .overlay {
                if state.isConverting {
                    ProgressAlert(
                        title: state.conversionTitle,
                        message: "Alert.ConvertingAudio.Text",
                        percentage: Binding(
                            get: { Int(state.conversionProgress * 100) },
                            set: { _ in }
                        ),
                        onCancel: nil
                    )
                    .transition(.opacity)
                }
            }
    }

    private func perform(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            state.showError(error.localizedDescription)
        }
        refreshFiles()
    }
}

extension View {
    func fileBrowserAlerts(state: Binding<FBState>, refreshFiles: @escaping () -> Void,
                           itemsDidMove: @escaping ([String: String]) -> Void) -> some View {
        self.modifier(FileBrowserAlerts(state: state, refreshFiles: refreshFiles, itemsDidMove: itemsDidMove))
    }
}
