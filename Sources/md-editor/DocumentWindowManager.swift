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

    func open(url: URL, origin: DocumentOrigin = .welcome) {
        if let existing = controllers.first(where: { $0.model.fileURL == url }) {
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
        panel.allowedContentTypes = MarkdownDocument.readableContentTypes
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            open(url: url, origin: origin)
        }
    }

    private func makeController(model: MarkdownDocument, origin: DocumentOrigin) {
        let controller = DocumentWindowController(model: model, origin: origin)
        controllers.append(controller)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func remove(_ controller: DocumentWindowController) {
        controllers.removeAll { $0 === controller }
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

    init(model: MarkdownDocument, origin: DocumentOrigin = .welcome) {
        self.model = model
        self.origin = origin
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
            guard let win, let model else { return }
            win.isDocumentEdited = model.isDirty
            win.title = model.displayName
            win.representedURL = model.fileURL
        }
        window = win
    }

    // MARK: Menu-facing actions

    @discardableResult
    func saveDocument() -> Bool {
        save(model)
    }

    func saveDocumentAs() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = MarkdownDocument.readableContentTypes
        panel.nameFieldStringValue = model.fileURL?.lastPathComponent ?? "Untitled.md"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try model.saveAs(url)
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
        } catch {
            presentSaveError(error)
        }
    }

    // MARK: Close guard

    /// The window's delegate, so this is where the closing origin is recorded
    /// for the teardown hook (welcome vs quit).
    func windowWillClose(_ notification: Notification) {
        AppDelegate.lastClosedDocumentOrigin = origin
        DocumentWindowManager.shared.remove(self)
    }

    /// Unsaved-changes guard: Save / Don't Save / Cancel.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard model.isDirty else { return true }
        // Text identical to what is on disk protects nothing: this only
        // happens after saving an intermediate state and then reverting to
        // the original, where closing would lose nothing either.
        if let url = model.fileURL,
           let onDisk = try? String(contentsOf: url, encoding: .utf8),
           onDisk == model.text {
            return true
        }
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
                panel.allowedContentTypes = MarkdownDocument.readableContentTypes
                panel.nameFieldStringValue = "Untitled.md"
                guard panel.runModal() == .OK, let url = panel.url else { return false }
                try model.saveAs(url)
                NSDocumentController.shared.noteNewRecentDocumentURL(url)
                return true
            }
            try model.save()
            return true
        } catch {
            presentSaveError(error)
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
