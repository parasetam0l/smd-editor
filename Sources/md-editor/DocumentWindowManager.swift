import AppKit
import Combine
import SwiftUI

/// Where a document window came from. Decides what happens when it closes:
/// welcome-origin documents bring the welcome back, Finder-origin ones end
/// the app once the last window is gone.
enum DocumentOrigin {
    case welcome
    case finder
}

/// Owns the document windows: one window per open file (plus untitled
/// buffers), deduped by URL, with the native dirty dot, proxy icon, an
/// unsaved-changes guard on close, and the shared window chrome. This replaces
/// the old DocumentGroup scene, so nothing in the document system can spawn
/// windows (or open panels) on us anymore.
@MainActor
final class DocumentWindowManager: NSObject, NSWindowDelegate {
    static let shared = DocumentWindowManager()
    private(set) var controllers: [DocumentWindowController] = []

    /// The controller behind the key window, for menu actions.
    var focused: DocumentWindowController? {
        controllers.first { $0.window === NSApp.keyWindow }
    }

    /// One window per file identity, symlinks and relative paths folded
    /// together so the same file cannot be open twice.
    static func identityKey(_ url: URL?) -> String? {
        url?.resolvingSymlinksInPath().standardized.path
    }

    func open(url: URL, origin: DocumentOrigin = .welcome) {
        if let existing = controllers.first(where: {
            Self.identityKey($0.model.fileURL) == Self.identityKey(url)
        }) {
            existing.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        do {
            // Opened files inherit the last used mode; new documents
            // (newUntitled) always start in split.
            let saved = UserDefaults.standard.string(forKey: "viewMode")
            let mode = ViewMode(rawValue: saved ?? "") ?? .split
            let model = try MarkdownDocument.open(url: url, viewMode: mode)
            makeController(model: model, origin: origin)
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
        } catch {
            let alert = NSAlert()
            alert.messageText = "The file “\(url.lastPathComponent)” couldn't be opened."
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    func newUntitled(origin: DocumentOrigin = .welcome) {
        makeController(model: MarkdownDocument(), origin: origin)
    }

    func openDocumentPanel(origin: DocumentOrigin = .welcome) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = MarkdownDocument.openContentTypes
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            open(url: url, origin: origin)
        }
    }

    /// Pull buffers written by an interrupted session back into windows. This
    /// runs before the plain file restore, which then dedupes against them, so
    /// a file that was open with unsaved edits comes back with those edits
    /// rather than with whatever last reached the disk.
    func restoreRecoveredBuffers() {
        for snapshot in RecoveryStore.shared.pending() {
            let url = snapshot.path.map { URL(fileURLWithPath: $0) }
            let exists = url.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
            var onDiskText: String?
            if let url, exists, let onDisk = try? MarkdownDocument.open(url: url) {
                if onDisk.text == snapshot.text {
                    // Nothing was lost: the file already holds the buffer.
                    RecoveryStore.shared.discard(id: snapshot.id)
                    continue
                }
                onDiskText = onDisk.text
            }
            if snapshot.text.isEmpty, !exists {
                RecoveryStore.shared.discard(id: snapshot.id)
                continue
            }
            let saved = UserDefaults.standard.string(forKey: "viewMode")
            let mode = ViewMode(rawValue: saved ?? "") ?? .split
            let model = MarkdownDocument(text: snapshot.text,
                                         fileURL: exists ? url : nil,
                                         viewMode: mode,
                                         savedText: onDiskText ?? "",
                                         isRecovered: true)
            makeController(model: model, origin: .welcome, recoveryID: snapshot.id)
        }
    }

    private func makeController(model: MarkdownDocument, origin: DocumentOrigin,
                                recoveryID: String? = nil) {
        let controller = DocumentWindowController(model: model, origin: origin,
                                                  recoveryID: recoveryID)
        controllers.append(controller)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        persistSession()
    }

    func remove(_ controller: DocumentWindowController) {
        controllers.removeAll { $0 === controller }
        persistSession()
    }

    /// Remember which files are open so an interrupted session can reopen
    /// them; untitled buffers have nothing on disk to restore.
    private func persistSession() {
        let paths = controllers.compactMap { $0.model.fileURL?.path }
        UserDefaults.standard.set(paths, forKey: "sessionURLs")
    }
}

/// One document window: chrome, title/proxy/dirty sync with the model, and
/// the unsaved-changes guard on close.
@MainActor
final class DocumentWindowController: NSObject, NSWindowDelegate {
    let model: MarkdownDocument
    let origin: DocumentOrigin
    /// Find/replace state for this window; menu items reach it via `focused`.
    let find = FindController()
    private var cancellable: AnyCancellable?
    private(set) var window: NSWindow?
    /// Identifies this window's recovery snapshot; a restored window reuses
    /// the id it was recovered from so the file is updated in place.
    private let recoveryID: String
    private var textCancellable: AnyCancellable?
    private var recoveryTask: Task<Void, Never>?

    init(model: MarkdownDocument, origin: DocumentOrigin = .welcome,
         recoveryID: String? = nil) {
        self.model = model
        self.origin = origin
        self.recoveryID = recoveryID ?? UUID().uuidString
        super.init()
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        win.title = model.displayName
        win.isReleasedWhenClosed = false
        // Same titlebar treatment as the welcome and settings windows.
        win.titlebarAppearsTransparent = true
        win.titlebarSeparatorStyle = .none
        win.styleMask.insert(.fullSizeContentView)
        // The compact toolbar keeps the bar's own band as thin as the mode
        // switch allows.
        win.toolbarStyle = .unifiedCompact
        win.isOpaque = true
        win.backgroundColor = .windowBackgroundColor
        win.representedURL = model.fileURL
        win.isDocumentEdited = model.isDirty
        win.isRestorable = false
        win.delegate = self
        win.contentView = NSHostingView(rootView: DocumentView(document: model, find: find))
        if let saved = AppDelegate.savedDocFrame(), saved.width > 200 {
            win.setFrame(saved, display: true)
        } else {
            win.center()
        }
        // Keep title, proxy icon and dirty dot in step with the model.
        cancellable = model.objectWillChange.sink { [weak win, weak model] in
            // objectWillChange fires before the mutation lands, so read the
            // dirty state on the next turn: sampling it here would compute
            // against the pre-edit text and miss the first edit's dot.
            DispatchQueue.main.async {
                guard let win, let model else { return }
                win.isDocumentEdited = model.isDirty
                win.title = model.displayName
                win.representedURL = model.fileURL
            }
        }
        window = win
        // Recovery is staged from the text with a debounce, so typing does
        // not pay for a disk write per keystroke while a crash loses at most
        // the last second of work.
        textCancellable = model.$text
            .dropFirst()
            .sink { [weak self] _ in self?.scheduleRecovery() }
        syncRecovery()
    }

    // MARK: Recovery

    private func scheduleRecovery() {
        recoveryTask?.cancel()
        recoveryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 750_000_000)
            guard !Task.isCancelled else { return }
            self?.syncRecovery()
        }
    }

    /// Writes the dirty buffer to the recovery store, or clears its snapshot
    /// once there is nothing left to lose.
    private func syncRecovery() {
        guard model.isDirty else {
            RecoveryStore.shared.discard(id: recoveryID)
            return
        }
        RecoveryStore.shared.stage(RecoverySnapshot(
            id: recoveryID,
            path: model.fileURL?.path,
            text: model.text,
            savedText: model.savedText,
            wasRecovered: model.isRecovered,
            modified: Date()))
    }

    // MARK: Menu-facing actions

    @discardableResult
    func saveDocument() -> Bool {
        save(model)
    }

    /// True only when the buffer actually landed in a file: a cancelled panel
    /// writes nothing, and a caller must not read "no error" as "saved".
    @discardableResult
    func saveDocumentAs() -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = MarkdownDocument.saveContentTypes
        panel.nameFieldStringValue = model.fileURL?.lastPathComponent ?? "Untitled.md"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        // A second window on the same file would give that file two sources
        // of truth; bring the open one forward instead.
        if let other = DocumentWindowManager.shared.controllers.first(where: {
            $0 !== self
                && DocumentWindowManager.identityKey($0.model.fileURL)
                    == DocumentWindowManager.identityKey(url)
        }) {
            let alert = NSAlert()
            alert.messageText = "“\(url.lastPathComponent)” is already open."
            alert.informativeText = "Each file gets one window, so the open one was brought forward instead."
            alert.runModal()
            other.window?.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return false
        }
        do {
            try model.saveAs(url)
            RecoveryStore.shared.discard(id: recoveryID)
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
            return true
        } catch {
            presentSaveError(error)
            return false
        }
    }

    // MARK: Close guard

    /// The window's delegate, so this is where the closing origin is recorded
    /// for the teardown hook (welcome vs quit).
    func windowWillClose(_ notification: Notification) {
        AppDelegate.lastClosedDocumentOrigin = origin
        recoveryTask?.cancel()
        // Reaching here means the close guard already ran: the buffer was
        // saved, or the user chose to discard it.
        RecoveryStore.shared.discard(id: recoveryID)
        DocumentWindowManager.shared.remove(self)
    }

    /// Unsaved-changes guard: Save / Don't Save / Cancel.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard model.isDirty else { return true }
        // Text identical to what is on disk protects nothing: this only
        // happens after saving an intermediate state and then reverting to
        // the original, where closing would lose nothing either.
        if let url = model.fileURL,
           let onDisk = try? String(contentsOf: url, encoding: model.fileEncoding),
           onDisk == model.text {
            return true
        }
        return promptUnsaved()
    }

    /// The Save / Don't Save / Cancel prompt, shared by window close and by
    /// app termination so ⌘Q can't bypass it. True when the buffer is safe
    /// to abandon.
    func promptUnsaved() -> Bool {
        let alert = NSAlert()
        alert.messageText = "“\(model.displayName)” has unsaved changes."
        alert.informativeText = "Do you want to save before closing?"
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            return save(model)
        case .alertSecondButtonReturn:
            // Discarded for good: the snapshot must not bring it back on the
            // next launch, and on the quit path this window may never see
            // windowWillClose.
            RecoveryStore.shared.discard(id: recoveryID)
            return true
        default:
            return false
        }
    }

    /// Save to the current URL, prompting for a location when untitled.
    /// Returns true when the buffer is safe (saved, or not dirty).
    private func save(_ model: MarkdownDocument) -> Bool {
        do {
            if model.fileURL == nil {
                let panel = NSSavePanel()
                panel.allowedContentTypes = MarkdownDocument.saveContentTypes
                panel.nameFieldStringValue = "Untitled.md"
                guard panel.runModal() == .OK, let url = panel.url else { return false }
                try model.saveAs(url)
                RecoveryStore.shared.discard(id: recoveryID)
                NSDocumentController.shared.noteNewRecentDocumentURL(url)
                return true
            }
            if model.hasExternalChanges(), !promptExternalChange() {
                return false
            }
            try model.save()
            RecoveryStore.shared.discard(id: recoveryID)
            return true
        } catch {
            presentSaveError(error)
            return false
        }
    }

    /// The file changed on disk after it was opened: overwrite another
    /// editor's work, move this buffer to a new file, or back off. True
    /// only when a write may proceed.
    private func promptExternalChange() -> Bool {
        let alert = NSAlert()
        alert.messageText = "“\(model.displayName)” changed on disk."
        alert.informativeText = "Another editor saved over this file. Overwrite their changes, or save this buffer to a new file?"
        alert.addButton(withTitle: "Save As…")
        alert.addButton(withTitle: "Overwrite")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            // Whether the write happened, not whether the buffer looks saved:
            // a clean buffer whose Save As was cancelled still holds text the
            // file on disk has moved past.
            return saveDocumentAs()
        case .alertSecondButtonReturn:
            // Discarded for good: the snapshot must not bring it back on the
            // next launch, and on the quit path this window may never see
            // windowWillClose.
            RecoveryStore.shared.discard(id: recoveryID)
            return true
        default:
            return false
        }
    }

    private func presentSaveError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "The changes couldn't be saved."
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
