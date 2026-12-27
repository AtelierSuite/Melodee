import SFBAudioEngine
import SwiftUI

struct FolderView: View {

    @State var fileManager: FilesystemManager
    @Environment(MediaPlayerManager.self) var mediaPlayer
    @Environment(ExternalFoldersManager.self) var externalFolders
    @Environment(NowPlayingBarManager.self) var nowPlayingBarManager

    @AppStorage("SelectedLibrarySource") var selectedSource: LibrarySource = .local
    @AppStorage("FileBrowserLayout") var layout: FileBrowserLayout = .list
    @AppStorage("FileBrowserGridColumns") var gridColumns: Int = GridCell.defaultPhoneColumns
    @AppStorage("FileBrowserGridCellSize") var gridCellSize: Double = GridCell.defaultPadCellSize
    @AppStorage(ResumePlaybackBehavior.storageKey) var resumePlaybackBehavior: ResumePlaybackBehavior = .ask
    @State var gridZoomStart: (columns: Int, cellSize: Double)?

    @State var currentDirectory: FSDirectory?
    @State var files: [any FilesystemObject] = []
    @State var state = FBState()
    @State var storageLocation: StorageLocation = .local
    @State var isCreatingPlaylist = false
    @State var isCreatingFolder = false
    @State var newFolderName: String = ""
    @State var isAttributionsPresented: Bool = false
    @State var searchText: String = ""
    @State var searchFolderResults: [FSDirectory] = []
    @State var searchFileResults: [FSFile] = []
    @State var dropTargetPath: String?
    @State var isSelecting: Bool = false
    @State var selectedPaths: Set<String> = []
    /// Increases on every refresh, so rows reload details of files changed in place, such as trimmed files.
    @State var fileListRevision: Int = 0

    var overrideStorageLocation: StorageLocation?
    var isLibraryRoot: Bool = false

    init(
        currentDirectory: FSDirectory? = nil,
        overrideStorageLocation: StorageLocation? = nil,
        isLibraryRoot: Bool = false,
        fileManager: FilesystemManager? = nil
    ) {
        self.currentDirectory = currentDirectory
        self.overrideStorageLocation = overrideStorageLocation
        self.isLibraryRoot = isLibraryRoot
        self._fileManager = State(initialValue: fileManager ?? FilesystemManager())
    }

    var isCloudAvailable: Bool {
        FileManager.default.ubiquityIdentityToken != nil
    }

    var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    @State var heightOfTitle: CGFloat = 1.0
    @State var isTitleHidden: Bool = false

    var body: some View {
        Group {
            switch layout {
            case .list: listContent
            case .grid: gridContent
            }
        }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > heightOfTitle
        } action: { _, isHidden in
            withAnimation {
                isTitleHidden = isHidden
            }
        }
        .navigationTitle(viewTitle())
        .melodeeOnscreenFolder(currentDirectoryURL())
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .automatic),
            prompt: Text("Search.Prompt")
        )
        .onChange(of: searchText) {
            performSearch()
            pruneSelection()
        }
        .onDisappear {
            // Leaving the folder, for example by switching library source, ends selection
            if isSelecting {
                stopSelecting()
            }
        }
        .playbackBarContentInset()
        .toolbar {
            if isSelecting {
                selectionToolbar
            } else {
                browsingToolbar
            }
        }
        .overlay {
            if isSearching {
                if searchFolderResults.isEmpty && searchFileResults.isEmpty {
                    ContentUnavailableView.search(text: searchText)
                }
            } else if files.count == 0 && currentDirectory == nil && state.isInitialLoadCompleted {
                if storageLocation == .local || storageLocation == .cloud {
                    ContentUnavailableView {
                        Label("FileBrowser.Tip.NoFiles.Title", systemImage: "questionmark.folder.fill")
                    } description: {
                        Text("FileBrowser.Tip.NoFiles.Text")
                    } actions: {
                        Button {
                            openInFilesApp()
                        } label: {
                            Text("FileBrowser.OpenInFiles")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            } else if files.count == 0 && state.isInitialLoadCompleted {
                ContentUnavailableView("FileBrowser.Hint", systemImage: "questionmark.folder")
                    .font(.body)
            }
        }
        .refreshable {
            refreshFiles()
        }
        .overlay {
            if state.isExtractingZIP {
                // TODO: ProgressAlert should be on a higher level
                //       (cover the entire view, instead of just the view inside the navigation stack
                ProgressAlert(title: "Alert.ExtractingZIP.Title",
                              message: "Alert.ExtractingZIP.Text",
                              percentage: $state.extractionPercentage) {
                    withAnimation(.easeOut.speed(2)) {
                        fileManager.extractionProgress?.cancel()
                        state.extractionPercentage = 0
                        state.isExtractingZIP = false
                    }
                }
            }
        }
        .environment(fileManager)
        .environment(\.fileListRevision, fileListRevision)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if let overrideStorageLocation {
                storageLocation = overrideStorageLocation
            }
            if !state.isInitialLoadCompleted {
                restoreSortPreference()
                refreshFiles()
            }
        }
        .onChange(of: state.fileBeingRenamed) { _, newValue in
            if let fileBeingRenamed = newValue {
                state.newFileName = fileBeingRenamed.name
            } else {
                state.newFileName = ""
            }
        }
        .onChange(of: state.directoryBeingRenamed) { _, newValue in
            if let directoryBeingRenamed = newValue {
                state.newDirectoryName = directoryBeingRenamed.name
            } else {
                state.newDirectoryName = ""
            }
        }
        .onChange(of: state.sortOption) {
            sortFiles()
            saveSortPreference()
        }
        .onChange(of: state.sortOrder) {
            sortFiles()
            saveSortPreference()
        }
        .fileBrowserAlerts(state: $state, refreshFiles: refreshFiles, itemsDidMove: itemsDidMove)
        .fileBrowserTrimActions(state: $state, refreshFiles: refreshFiles)
        .tagEditorPresentation($state.tagEditorPresentation, onDismiss: refreshFiles)
        .subtitleEditorPresentation($state.subtitleEditorPresentation, onChange: refreshFiles)
        .sheet(item: $state.batchRenamePresentation) { presentation in
            BatchRenameView(
                files: presentation.files,
                scopeRootURL: scopeRootURL(),
                fileManager: fileManager
            ) {
                refreshFiles()
            }
        }
        .sheet(isPresented: $isCreatingPlaylist) {
            CreatePlaylistSheet(
                scopeRootURL: scopeRootURL(),
                saveDirectoryURL: currentDirectoryURL(),
                fileManager: fileManager
            ) {
                refreshFiles()
            }
        }
        .sheet(isPresented: $isAttributionsPresented) {
            NavigationStack {
                MoreLicensesView()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button(role: .close) {
                                isAttributionsPresented = false
                            }
                        }
                    }
            }
        }
        .alert("Alert.CreateFolder.Title", isPresented: $isCreatingFolder) {
            TextField("Shared.NewDirectoryName", text: $newFolderName)
            Button("Shared.Create") {
                createFolder()
            }
            .disabled(newFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Shared.Cancel", role: .cancel) {
                newFolderName = ""
            }
        }
    }

    var listContent: some View {
        List {
            if isSearching {
                if !searchFolderResults.isEmpty {
                    Section("Search.Folders") {
                        ForEach(searchFolderResults, id: \.path) { directory in
                            fileBrowserRow(for: directory)
                        }
                    }
                }
                if !searchFileResults.isEmpty {
                    Section("Search.Files") {
                        ForEach(searchFileResults, id: \.path) { file in
                            fileBrowserRow(for: file)
                        }
                    }
                }
            } else {
                Section {
                    if !isLibraryRoot {
                        folderTitle
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                            .listRowBackground(Color.clear)
                    }
                    folderActions
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 16, trailing: 16))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden, edges: .top)
                        .alignmentGuide(.listRowSeparatorLeading) { _ in
                            return 0.0
                        }
                }
                .listSectionSeparator(.hidden, edges: .top)
                Section {
                    ForEach(files, id: \.path) { file in
                        fileBrowserRow(for: file)
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    var gridContent: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0.0) {
                if isSearching {
                    if !searchFolderResults.isEmpty {
                        gridSection("Search.Folders", items: searchFolderResults)
                    }
                    if !searchFileResults.isEmpty {
                        gridSection("Search.Files", items: searchFileResults)
                    }
                } else {
                    if !isLibraryRoot {
                        folderTitle
                            .padding(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                    }
                    folderActions
                        .padding(EdgeInsets(top: 8, leading: 16, bottom: 16, trailing: 16))
                    fileGrid(files)
                }
            }
        }
        .simultaneousGesture(gridZoomGesture)
    }

    /// Pinching changes the number of columns on iPhone, and the cell size on iPad.
    var gridZoomGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = gridZoomStart ?? (gridColumns, gridCellSize)
                if gridZoomStart == nil {
                    gridZoomStart = start
                }
                let magnification = max(value.magnification, 0.01)
                if GridCell.usesFixedColumns {
                    let range = GridCell.phoneColumnRange
                    let columns = min(max(Int((Double(start.columns) / magnification).rounded()),
                                          range.lowerBound), range.upperBound)
                    if columns != gridColumns {
                        withAnimation(.snappy) {
                            gridColumns = columns
                        }
                    }
                } else {
                    let range = GridCell.padCellSizeRange
                    let size = min(max(start.cellSize * magnification, range.lowerBound), range.upperBound)
                    // Step the size so the grid doesn't relayout on every tiny movement
                    let steppedSize = (size / 4.0).rounded() * 4.0
                    if steppedSize != gridCellSize {
                        gridCellSize = steppedSize
                    }
                }
            }
            .onEnded { _ in
                gridZoomStart = nil
            }
    }

    var gridColumnItems: [GridItem] {
        if GridCell.usesFixedColumns {
            let columns = min(max(gridColumns, GridCell.phoneColumnRange.lowerBound),
                              GridCell.phoneColumnRange.upperBound)
            let spacing: CGFloat = columns > 3 ? 8.0 : 12.0
            return Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: columns)
        } else {
            let size = min(max(gridCellSize, GridCell.padCellSizeRange.lowerBound),
                           GridCell.padCellSizeRange.upperBound)
            return [GridItem(.adaptive(minimum: size, maximum: size * 1.25), spacing: 12.0, alignment: .top)]
        }
    }

    func gridSection(_ title: LocalizedStringKey, items: [any FilesystemObject]) -> some View {
        Section {
            fileGrid(items)
        } header: {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(EdgeInsets(top: 16, leading: 16, bottom: 8, trailing: 16))
        }
    }

    func fileGrid(_ items: [any FilesystemObject]) -> some View {
        LazyVGrid(
            columns: gridColumnItems,
            alignment: .leading,
            spacing: 16.0
        ) {
            ForEach(items, id: \.path) { file in
                fileBrowserRow(for: file)
            }
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 16.0)
        .padding(.bottom, 16.0)
    }

    var folderTitle: some View {
        Text(viewTitle())
            .font(.largeTitle)
            .textCase(.none)
            .bold()
            .foregroundColor(.primary)
            .textSelection(.enabled)
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.size.height
            } action: { height in
                heightOfTitle = height
            }
            .opacity(isTitleHidden ? 0 : 1)
    }

    var folderActions: some View {
        HStack(alignment: .center, spacing: 8.0) {
            Group {
                ActionButton(text: "Shared.PlayAll", icon: "Play", isPrimary: true) {
                    mediaPlayer.stop()
                    for file in files {
                        if let file = file as? FSFile, file.isPlayableMedia() {
                            mediaPlayer.queueLast(file: file)
                        }
                    }
                    mediaPlayer.play()
                }
                .disabled(!folderContainsPlayableMedia())
                ActionButton(text: "Shared.Shuffle", icon: "Shuffle", isPrimary: false) {
                    // A folder of only subfolders, such as an artist's albums, shuffles them all
                    shuffle(includingFolders: !folderContainsPlayableMedia())
                }
                .contextMenu {
                    Button {
                        shuffle(includingFolders: false)
                    } label: {
                        Label("Shared.Shuffle", systemImage: "shuffle")
                    }
                    .disabled(!folderContainsPlayableMedia())
                    Button {
                        shuffle(includingFolders: true)
                    } label: {
                        Label("Shared.Shuffle.IncludingFolders", systemImage: "shuffle")
                    }
                    .disabled(!folderContainsSubfolders())
                }
                .disabled(!folderContainsPlayableMedia() && !folderContainsSubfolders())
            }
            .frame(maxWidth: .infinity)
            sortMenu
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    var layoutPicker: some View {
        Picker("FileBrowser.Layout", selection: $layout) {
            Label("FileBrowser.Layout.Grid", systemImage: "square.grid.2x2")
                .tag(FileBrowserLayout.grid)
            Label("FileBrowser.Layout.List", systemImage: "list.bullet")
                .tag(FileBrowserLayout.list)
        }
        .pickerStyle(.palette)
    }

    var resumePlaybackPicker: some View {
        Picker(selection: $resumePlaybackBehavior) {
            Text("ResumePlayback.Ask")
                .tag(ResumePlaybackBehavior.ask)
            Text("ResumePlayback.StartFromBeginning")
                .tag(ResumePlaybackBehavior.startFromBeginning)
            Text("ResumePlayback.ContinueFromLastPosition")
                .tag(ResumePlaybackBehavior.continueFromLastPosition)
        } label: {
            Label("ResumePlayback.Title", systemImage: "clock.arrow.circlepath")
        }
        .pickerStyle(.menu)
    }

    var sortMenu: some View {
        Menu {
            Section("Sort.Title") {
                Picker("Sort.SortBy", selection: $state.sortOption) {
                    Label("Sort.FileName", systemImage: "doc")
                        .tag(SortOption.fileName)
                    Label("Sort.TrackTitle", systemImage: "music.note")
                        .tag(SortOption.trackTitle)
                    Label("Sort.TrackNumber", systemImage: "number")
                        .tag(SortOption.trackNumber)
                    Label("Sort.AlbumName", systemImage: "square.stack")
                        .tag(SortOption.albumName)
                    Label("Sort.ArtistName", systemImage: "music.mic")
                        .tag(SortOption.artistName)
                    Label("Sort.DateAdded", systemImage: "calendar")
                        .tag(SortOption.dateAdded)
                }
            }
            .labelsVisibility(.visible)
            .menuActionDismissBehavior(.disabled)
            Section {
                Picker("Sort.Order", selection: $state.sortOrder) {
                    Label("Sort.Ascending", systemImage: "arrow.up")
                        .tag(SortOrder.ascending)
                    Label("Sort.Descending", systemImage: "arrow.down")
                        .tag(SortOrder.descending)
                }
            }
            .menuActionDismissBehavior(.disabled)
        } label: {
            Image(systemName: "arrow.up.arrow.down")
                .resizable()
                .scaledToFit()
                .frame(width: 18.0, height: 18.0)
                .bold()
                .frame(width: 24.0, height: 24.0)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel("Sort.Title")
    }

    @ViewBuilder
    func fileBrowserRow(for file: any FilesystemObject) -> some View {
        if isSelecting {
            let isSelected = selectedPaths.contains(file.path)
            FBSelectableRow(item: file, layout: layout, isSelected: isSelected) {
                toggleSelection(of: file)
            }
            .listRowBackground(isSelected && layout == .list ? Color.accentColor.opacity(0.12) : Color.clear)
        } else {
            browsingRow(for: file)
        }
    }

    @ViewBuilder
    func browsingRow(for file: any FilesystemObject) -> some View {
        let isDropTarget = dropTargetPath == file.path
        Group {
            if let directory = file as? FSDirectory {
                FBDirectoryRow(directory: directory, storageLocation: storageLocation, layout: layout)
                    // Dropping files and folders on a folder moves them into it
                    .dropDestination(for: URL.self) { urls, _ in
                        moveItems(urls, into: directory)
                    } isTargeted: { isTargeted in
                        if isTargeted {
                            dropTargetPath = directory.path
                        } else if dropTargetPath == directory.path {
                            dropTargetPath = nil
                        }
                    }
            } else if let file = file as? FSFile {
                fileRow(for: file)
            }
        }
        .background {
            if layout == .grid && isDropTarget {
                RoundedRectangle(cornerRadius: 12.0)
                    .fill(Color.accentColor.opacity(0.2))
                    .padding(-4.0)
            }
        }
        .draggable(URL(fileURLWithPath: file.path))
        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: layout == .grid ? 10.0 : 0.0))
        .contextMenu {
            FBContextMenu(state: $state, file: file, extractZIPAction: {
                if let file = file as? FSFile {
                    extractZIP(file: file)
                }
            }, refreshFilesAction: {
                refreshFiles()
            })
        }
        .listRowBackground(isDropTarget ? Color.accentColor.opacity(0.2) : Color.clear)
    }

    /// Moves items dragged from this library into a folder. Items from other apps aren't moved.
    func moveItems(_ urls: [URL], into directory: FSDirectory) -> Bool {
        let scopePath = FilesystemManager.normalizedPath(scopeRootURL().path(percentEncoded: false))
        let libraryURLs = urls.filter { url in
            url.isFileURL && FilesystemManager.normalizedPath(url.path(percentEncoded: false)).hasPrefix(scopePath + "/")
        }
        guard !libraryURLs.isEmpty else { return false }
        let result = FilesystemManager.move(libraryURLs, into: URL(fileURLWithPath: directory.path))
        itemsDidMove(result.movedPaths)
        refreshFiles()
        if let failure = result.failures.first {
            state.showError(failure.localizedDescription)
        }
        return !result.movedPaths.isEmpty
    }

    /// Points playlists, the queue and saved play times at files and folders after they were renamed or moved.
    func itemsDidMove(_ movedPaths: [String: String]) {
        guard !movedPaths.isEmpty else { return }
        let failures = fileManager.updatePlaylists(in: scopeRootURL(), movedPaths: movedPaths)
        mediaPlayer.updateQueuedFilePaths(afterMoving: movedPaths)
        if !failures.isEmpty {
            state.showError(failures.map { "\($0.fileName): \($0.reason)" }.joined(separator: "\n"))
        }
    }

    @ViewBuilder
    func fileRow(for file: FSFile) -> some View {
        switch file.type {
        case .audio, .video: FBAudioFileRow(file: file, layout: layout)
        case .image: FBNavigationFileRow(file: file, layout: layout, path: .imageViewer(file: file))
        case .text: FBNavigationFileRow(file: file, layout: layout, path: .textViewer(file: file))
        case .pdf: FBNavigationFileRow(file: file, layout: layout, path: .pdfViewer(file: file))
        case .zip: FBZipFileRow(file: file, layout: layout) { extractZIP(file: file) }
        case .playlist:
            FBNavigationFileRow(file: file, layout: layout,
                                path: .playlistViewer(file: file, scopeRootURL: scopeRootURL()))
        default: FBFileLabel(file: file, layout: layout)
        }
    }

    func performSearch() {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            searchFolderResults = []
            searchFileResults = []
            return
        }
        let results = fileManager.search(matching: query, in: currentDirectoryURL())
        searchFolderResults = results.folders.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
        searchFileResults = results.files.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    func createFolder() {
        let trimmedName = newFolderName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }
        let folderURL = currentDirectoryURL().appendingPathComponent(trimmedName, isDirectory: true)
        do {
            try fileManager.createDirectory(at: folderURL)
        } catch {
            state.showError(error.localizedDescription)
        }
        newFolderName = ""
        refreshFiles()
    }

    func currentDirectoryURL() -> URL {
        if let currentDirectory {
            return URL(fileURLWithPath: currentDirectory.path)
        }
        return scopeRootURL()
    }

    func scopeRootURL() -> URL {
        switch storageLocation {
        case .local:
            return fileManager.documentsDirectoryURL ?? FileManager.default.temporaryDirectory
        case .cloud:
            return fileManager.cloudDocumentsDirectoryURL ?? FileManager.default.temporaryDirectory
        case .external:
            let directoryURL = currentDirectory.map { URL(fileURLWithPath: $0.path) } ?? fileManager.directory
                ?? FileManager.default.temporaryDirectory
            return externalFolders.resolvedURLs.values
                .filter { FilesystemManager.isPath(directoryURL.path(percentEncoded: false), atOrInside: $0) }
                .max { $0.pathComponents.count < $1.pathComponents.count } ?? directoryURL
        }
    }

    func sortPreferenceKey() -> String {
        let folderURL = currentDirectory.map { URL(fileURLWithPath: $0.path) } ?? scopeRootURL()
        var roots: [(id: String, url: URL)] = []
        if let documentsDirectoryURL = fileManager.documentsDirectoryURL {
            roots.append(("local", documentsDirectoryURL))
        }
        if let cloudDocumentsDirectoryURL = fileManager.cloudDocumentsDirectoryURL {
            roots.append(("cloud", cloudDocumentsDirectoryURL))
        }
        for (id, url) in externalFolders.resolvedURLs {
            roots.append(("external:\(id.uuidString)", url))
        }
        return FolderSortStore.key(for: folderURL, roots: roots)
    }

    func restoreSortPreference() {
        guard let preference = FolderSortStore.preference(for: sortPreferenceKey()) else { return }
        state.sortOption = preference.option
        state.sortOrder = preference.order
    }

    func saveSortPreference() {
        FolderSortStore.save(option: state.sortOption, order: state.sortOrder, for: sortPreferenceKey())
    }

    func updateFileManagerDirectory() {
        switch storageLocation {
        case .local:
            fileManager.directory = fileManager.documentsDirectoryURL
        case .cloud:
            fileManager.directory = fileManager.cloudDocumentsDirectoryURL
        case .external:
            if let currentDirectory {
                fileManager.directory = URL(fileURLWithPath: currentDirectory.path)
            }
        }
    }

    func viewTitle() -> String {
        switch storageLocation {
        case .cloud:
            return currentDirectory?.name ??
            NSLocalizedString("Shared.iCloudDrive", comment: "")
        case .local:
            return currentDirectory?.name ??
            NSLocalizedString("Shared.OnMyDevice", comment: "")
        case .external:
            return currentDirectory?.name ?? fileManager.directory?.lastPathComponent ??
            NSLocalizedString("ViewTitle.Files", comment: "")
        }
    }

    func refreshFiles() {
        updateFileManagerDirectory()
        withAnimation {
            if let path = currentDirectory?.path {
                self.files = fileManager.files(in: URL(fileURLWithPath: path), recursive: false)
            } else {
                self.files = fileManager.files(recursive: false)
            }
            sortFiles()
            state.isInitialLoadCompleted = true
        }
        #if DEBUG && ATELIER_SCREENSHOTS && targetEnvironment(simulator)
        if let name = UserDefaults.standard.string(forKey: "ScreenshotTag"),
           let file = files.compactMap({ $0 as? FSFile }).first(where: { $0.name == name }) {
            state.tagEditorPresentation = TagEditorPresentation(files: [file])
        }
        #endif
        fileListRevision += 1
        performSearch()
        pruneSelection()
        if isSelecting && selectableFiles().isEmpty {
            stopSelecting()
        }
    }

    func extractZIP(file: FSFile) {
        withAnimation(.easeOut.speed(2)) {
            state.isExtractingZIP = true
        }
        UIApplication.shared.isIdleTimerDisabled = true
        nonisolated(unsafe) let fileManagerRef = fileManager
        fileManager.extractFiles(file: file) {
            MainActor.assumeIsolated {
                state.extractionPercentage =
                    Int((fileManagerRef.extractionProgress?.fractionCompleted ?? 0) * 100)
            }
        } onError: { error in
            MainActor.assumeIsolated {
                UIApplication.shared.isIdleTimerDisabled = false
                withAnimation(.easeOut.speed(2)) {
                    state.isExtractingZIP = false
                    state.errorText = error
                }
                state.isErrorAlertPresenting = true
            }
        } onCompletion: {
            MainActor.assumeIsolated {
                UIApplication.shared.isIdleTimerDisabled = false
                withAnimation(.easeOut.speed(2)) {
                    state.isExtractingZIP = false
                }
                refreshFiles()
            }
        }
    }

    func folderContainsPlayableMedia() -> Bool {
        files.contains { ($0 as? FSFile)?.isPlayableMedia() ?? false }
    }

    func folderContainsSubfolders() -> Bool {
        files.contains { $0 is FSDirectory }
    }

    func shuffle(includingFolders: Bool) {
        let playableFiles: [FSFile] = if includingFolders {
            fileManager.playableFiles(in: currentDirectoryURL())
        } else {
            files.compactMap { $0 as? FSFile }.filter { $0.isPlayableMedia() }
        }
        guard !playableFiles.isEmpty else { return }
        mediaPlayer.stop()
        for file in playableFiles.shuffled() {
            mediaPlayer.queueLast(file: file)
        }
        mediaPlayer.play()
    }

    func sortFiles() {
        // Separate into groups: folders > playlists > audio tracks > other files
        var directories = files.filter { $0 is FSDirectory }
        let allFiles = files.compactMap { $0 as? FSFile }
        var playlists: [any FilesystemObject] = allFiles.filter { $0.type == .playlist }
        var audioFiles: [any FilesystemObject] = allFiles.filter { $0.type == .audio }
        var otherFiles: [any FilesystemObject] = allFiles.filter {
            $0.type != .playlist && $0.type != .audio
        }

        var dateCache: [String: Date] = [:]
        if state.sortOption == .dateAdded {
            for item in files {
                dateCache[item.path] = URL(filePath: item.path).dateAdded
            }
        }

        func compareDatesAdded(_ lhs: any FilesystemObject, _ rhs: any FilesystemObject) -> ComparisonResult {
            (dateCache[lhs.path] ?? .distantPast).compare(dateCache[rhs.path] ?? .distantPast)
        }

        // Items without tags are sorted by name, unless sorting by date added
        func isOrderedBefore(_ lhs: any FilesystemObject, _ rhs: any FilesystemObject) -> Bool {
            let dateComparison = state.sortOption == .dateAdded ? compareDatesAdded(lhs, rhs) : .orderedSame
            let resolved = dateComparison == .orderedSame
                ? lhs.name.localizedStandardCompare(rhs.name)
                : dateComparison
            return state.sortOrder == .ascending
                ? resolved == .orderedAscending
                : resolved == .orderedDescending
        }

        directories.sort(by: isOrderedBefore)
        playlists.sort(by: isOrderedBefore)

        // Skip evicted iCloud files to avoid triggering downloads that would freeze the UI
        var tagCache: [String: AudioFile] = [:]
        if state.sortOption != .fileName && state.sortOption != .dateAdded {
            for item in audioFiles {
                if let file = item as? FSFile, file.isTaggableAudio(), !file.isEvicted(),
                   let audioFile = AudioFile.read(for: file) {
                    tagCache[file.path] = audioFile
                }
            }
        }

        audioFiles.sort { lhs, rhs in
            guard let lhsFile = lhs as? FSFile, let rhsFile = rhs as? FSFile else {
                return false
            }
            let comparison: ComparisonResult
            switch state.sortOption {
            case .fileName:
                comparison = lhsFile.name.localizedStandardCompare(rhsFile.name)
            case .trackTitle:
                let lhsTitle = tagCache[lhsFile.path]?.title ?? ""
                let rhsTitle = tagCache[rhsFile.path]?.title ?? ""
                comparison = lhsTitle.localizedStandardCompare(rhsTitle)
            case .trackNumber:
                let lhsTrack = tagCache[lhsFile.path]?.trackNumber ?? Int.max
                let rhsTrack = tagCache[rhsFile.path]?.trackNumber ?? Int.max
                if lhsTrack != rhsTrack {
                    comparison = lhsTrack < rhsTrack ? .orderedAscending : .orderedDescending
                } else {
                    comparison = .orderedSame
                }
            case .albumName:
                let lhsAlbum = tagCache[lhsFile.path]?.albumTitle ?? ""
                let rhsAlbum = tagCache[rhsFile.path]?.albumTitle ?? ""
                comparison = lhsAlbum.localizedStandardCompare(rhsAlbum)
            case .artistName:
                let lhsArtist = tagCache[lhsFile.path]?.artist ?? ""
                let rhsArtist = tagCache[rhsFile.path]?.artist ?? ""
                comparison = lhsArtist.localizedStandardCompare(rhsArtist)
            case .dateAdded:
                comparison = compareDatesAdded(lhsFile, rhsFile)
            }

            // Fall back to file name when primary sort values are equal
            let resolved = comparison == .orderedSame
                ? lhsFile.name.localizedStandardCompare(rhsFile.name)
                : comparison
            return state.sortOrder == .ascending
                ? resolved == .orderedAscending
                : resolved == .orderedDescending
        }

        otherFiles.sort(by: isOrderedBefore)

        files = directories + playlists + audioFiles + otherFiles
    }

    func openInFilesApp() {
        guard let filesUrl = FileManager.default.urls(
            for: .documentDirectory,
            in: .userDomainMask
        ).first else { return }
        let sharedDocumentsUrlString: String = filesUrl.absoluteString.replacingOccurrences(
            of: "file://",
            with: "shareddocuments://"
        )
        guard let sharedDocumentsUrl = URL(string: sharedDocumentsUrlString) else { return }
        if UIApplication.shared.canOpenURL(sharedDocumentsUrl) {
            UIApplication.shared.open(sharedDocumentsUrl, options: [:])
        }
    }
}
