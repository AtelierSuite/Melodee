import Foundation

struct TagEditorPresentation: Identifiable {
    let id = UUID()
    let files: [FSFile]
}

struct TrimPresentation: Identifiable {
    let id = UUID()
    let file: FSFile
}

struct SubtitleEditorPresentation: Identifiable {
    let id = UUID()
    let file: FSFile
}

struct FBState {
    var isInitialLoadCompleted: Bool = false

    var tagEditorPresentation: TagEditorPresentation?

    var isRenamingFile: Bool = false
    var fileBeingRenamed: FSFile?
    var newFileName: String = ""

    var batchRenamePresentation: BatchRenamePresentation?

    var isRenamingDirectory: Bool = false
    var directoryBeingRenamed: FSDirectory?
    var newDirectoryName: String = ""

    var isDeletingFileOrDirectory: Bool = false
    var fileOrDirectoryBeingDeleted: (any FilesystemObject)?

    var isExtractingZIP: Bool = false
    var extractionPercentage: Int = 0
    var isErrorAlertPresenting: Bool = false
    var errorText: String = ""

    var isConverting: Bool = false
    var conversionTitle: String = "Alert.ConvertingAudio.Title"
    var conversionProgress: Double = 0.0

    var trimPresentation: TrimPresentation?
    var subtitleEditorPresentation: SubtitleEditorPresentation?
    var pasteTrimFiles: [FSFile] = []
    var isPasteTrimConfirmationPresented: Bool = false
    var fileBeingRestored: FSFile?
    var isRestoreConfirmationPresented: Bool = false
    var batchTrimPresentation: BatchTrimPresentation?
    var pendingBatchTrim: (files: [FSFile], cuts: BatchTrimCuts)?
    var restoreFiles: [FSFile] = []
    var isBatchRestoreConfirmationPresented: Bool = false
    var trimAlertMessage: String?

    var sortOption: SortOption = .fileName
    var sortOrder: SortOrder = .ascending

    mutating func showError(_ text: String) {
        errorText = text
        isErrorAlertPresenting = true
    }
}
