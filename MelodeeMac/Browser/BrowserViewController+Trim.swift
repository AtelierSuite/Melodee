//
//  BrowserViewController+Trim.swift
//  Melodee
//

import AppKit
import SwiftUI

extension BrowserViewController {

    static func trimmableFiles(in items: [BrowserItem]) -> [FSFile] {
        items.compactMap(\.file).filter(MediaTrimmer.canTrim)
    }

    func addTrimItems(to menu: NSMenu, for targets: [BrowserItem]) {
        let files = Self.trimmableFiles(in: targets)
        guard !files.isEmpty else { return }
        func add(_ key: String, _ action: Selector, isEnabled: Bool = true) {
            let item = NSMenuItem(title: MacText.shared(key), action: isEnabled ? action : nil, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        let restorableCount = files.filter(MediaTrimmer.hasOriginal).count
        if targets.count == 1 {
            add("Trim.Ellipsis", #selector(trimTargets(_:)))
            if CopiedTrim.clipboard != nil {
                add("Trim.Paste", #selector(pasteTrimOntoTargets(_:)))
            }
            if restorableCount > 0 {
                add("Trim.Restore", #selector(restoreTargetOriginals(_:)))
            }
        } else {
            add("Trim.Paste", #selector(pasteTrimOntoTargets(_:)), isEnabled: CopiedTrim.clipboard != nil)
            add("Trim.Batch.Ellipsis", #selector(batchTrimTargets(_:)))
            if restorableCount > 0 {
                add("Trim.Restore.Batch", #selector(restoreTargetOriginals(_:)))
            }
        }
        menu.addItem(.separator())
    }

    @objc func trimTargets(_ sender: Any?) {
        trim(contextMenuTargets)
    }

    @objc func pasteTrimOntoTargets(_ sender: Any?) {
        pasteTrim(onto: contextMenuTargets)
    }

    @objc func batchTrimTargets(_ sender: Any?) {
        batchTrim(contextMenuTargets)
    }

    @objc func restoreTargetOriginals(_ sender: Any?) {
        restoreOriginals(of: contextMenuTargets)
    }

    // MARK: - Actions

    func trim(_ trimmedItems: [BrowserItem]) {
        guard trimmedItems.count == 1, let file = Self.trimmableFiles(in: trimmedItems).first,
              view.window?.attachedSheet == nil else { return }
        var sheet: NSViewController?
        let rootView = TrimmerMacView(
            file: file,
            onChange: { [weak self] in
                self?.filesDidChange([file])
            },
            onClose: { [weak self] in
                if let sheet {
                    self?.dismiss(sheet)
                }
            }
        )
        let hostingController = NSHostingController(rootView: rootView)
        sheet = hostingController
        presentAsSheet(hostingController)
    }

    func pasteTrim(onto pastedItems: [BrowserItem]) {
        let files = Self.trimmableFiles(in: pastedItems)
        guard !files.isEmpty, let copiedTrim = CopiedTrim.clipboard, let window = view.window,
              window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.messageText = copiedTrim.sourceName.map { String(localized: "Trim.Paste.Title.\($0)") }
            ?? MacText.shared("Trim.Paste")
        alert.addButton(withTitle: MacText.shared("Trim.Paste.FromEnd"))
        alert.addButton(withTitle: MacText.shared("Trim.Paste.KeepLength"))
        alert.addButton(withTitle: MacText.shared("Shared.Cancel"))
        alert.beginSheetModal(for: window) { [weak self] response in
            let anchor: CopiedTrim.Anchor
            switch response {
            case .alertFirstButtonReturn: anchor = .endOfFile
            case .alertSecondButtonReturn: anchor = .keptLength
            default: return
            }
            self?.trimFiles(files) { copiedTrim.range(forDuration: $0, anchor: anchor) }
        }
    }

    func batchTrim(_ trimmedItems: [BrowserItem]) {
        let files = Self.trimmableFiles(in: trimmedItems)
        guard !files.isEmpty, view.window?.attachedSheet == nil else { return }
        var sheet: NSViewController?
        let rootView = BatchTrimMacView(
            fileCount: files.count,
            onTrim: { [weak self] cuts in
                self?.trimFiles(files) { cuts.range(forDuration: $0) }
            },
            onClose: { [weak self] in
                if let sheet {
                    self?.dismiss(sheet)
                }
            }
        )
        let hostingController = NSHostingController(rootView: rootView)
        sheet = hostingController
        presentAsSheet(hostingController)
    }

    func restoreOriginals(of restoredItems: [BrowserItem]) {
        let files = Self.trimmableFiles(in: restoredItems).filter(MediaTrimmer.hasOriginal)
        guard let first = files.first, let window = view.window, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        let title = MacText.shared(files.count == 1 ? "Trim.Restore" : "Trim.Restore.Batch")
        alert.messageText = title
        alert.informativeText = files.count == 1
            ? String(localized: "Trim.Restore.Message.\(first.name)")
            : String(localized: "Trim.Restore.Batch.Message.\(files.count)")
        alert.addButton(withTitle: title).hasDestructiveAction = true
        alert.addButton(withTitle: MacText.shared("Shared.Cancel"))
        alert.beginSheetModal(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn, let self else { return }
            var failures: [String] = []
            for file in files {
                do {
                    try MediaTrimmer.restoreOriginal(of: file)
                } catch {
                    failures.append("\(file.name): \(error.localizedDescription)")
                }
            }
            filesDidChange(files)
            showTrimMessages(failures)
        }
    }

    /// Trims each file to the range picked from its original's length, skipping files it returns nil for.
    private func trimFiles(_ files: [FSFile],
                           rangeForDuration: @escaping (TimeInterval) -> ClosedRange<TimeInterval>?) {
        guard !files.isEmpty else { return }
        let model = TrimProgressModel()
        let progressSheet = NSHostingController(rootView: TrimProgressMacView(model: model))
        presentAsSheet(progressSheet)
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Trimming")
        Task {
            let messages = await MediaTrimmer.trim(files, rangeForDuration: rangeForDuration) {
                model.progress = $0
            }
            ProcessInfo.processInfo.endActivity(activity)
            dismiss(progressSheet)
            filesDidChange(files)
            showTrimMessages(messages)
        }
    }

    private func filesDidChange(_ files: [FSFile]) {
        ThumbnailCache.shared.removeThumbnails(forPaths: Set(files.map(\.path)))
        for file in files {
            MacServices.shared.player.fileDidChangeOnDisk(atPath: file.path)
        }
        reload()
    }

    private func showTrimMessages(_ messages: [String]) {
        guard !messages.isEmpty, let window = view.window else { return }
        let alert = NSAlert()
        alert.messageText = MacText.shared("Trim.Error.Title")
        alert.informativeText = messages.joined(separator: "\n")
        alert.addButton(withTitle: MacText.shared("Shared.OK"))
        alert.beginSheetModal(for: window)
    }
}
