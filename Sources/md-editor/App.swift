import SwiftUI
import AppKit

@main
struct MDEditorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument()) { configuration in
            DocumentView(document: configuration.$document, fileURL: configuration.fileURL)
        }
        .commands {
            DocumentCommands()
        }
    }
}

/// Keeps window behavior predictable: every opened document gets its own
/// window (never window tabs), and windows are not snapshotted for macOS
/// state restoration, so relaunching never stacks a pile of old windows.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        MainActor.assumeIsolated {
            AppDelegate.markAllWindowsNonRestorable()
            AppDelegate.configureWindowChrome()
        }
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in
                AppDelegate.markKeyWindowNonRestorable()
                AppDelegate.configureWindowChrome()
            }
        }
        // DocumentGroup also opens a blank "Untitled" window at launch; when a
        // real document window is present, drop the stray empty one.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            AppDelegate.closeStrayUntitledWindowIfNeeded()
        }
        // Once, ask to become the default .md viewer (macOS requires the user
        // to confirm, so this offers guidance rather than forcing it).
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            AppDelegate.offerDefaultViewerIfNeeded()
        }
    }
}

@MainActor
private extension AppDelegate {
    static func markAllWindowsNonRestorable() {
        for window in NSApp.windows { window.isRestorable = false }
    }

    static func markKeyWindowNonRestorable() {
        for window in NSApp.windows where window.isKeyWindow { window.isRestorable = false }
    }



    /// Non-opaque window with a transparent, full-size titlebar so the
    /// FrostedBackground material shows through everywhere, including under
    /// the toolbar (liquid-glass look).
    static func configureWindowChrome() {
        for window in NSApp.windows {
            window.titlebarAppearsTransparent = true
            window.styleMask.insert(.fullSizeContentView)
            window.isOpaque = false
            window.backgroundColor = .clear
            guard let content = window.contentView,
                  !(content is NSVisualEffectView) else { continue }
            // Wrap the whole content (incl. under the titlebar) in a frosted
            // material so the glass is uniform across the window.
            let effect = NSVisualEffectView(frame: content.frame)
            effect.material = .windowBackground
            effect.blendingMode = .behindWindow
            effect.state = .active
            effect.autoresizingMask = [.width, .height]
            content.autoresizingMask = [.width, .height]
            window.contentView = effect
            effect.addSubview(content)
        }
    }

    static func closeStrayUntitledWindowIfNeeded() {
        guard NSApp.windows.contains(where: { $0.title != "Untitled" }) else { return }
        for window in NSApp.windows where window.title == "Untitled" {
            window.close()
        }
    }

    /// One-time prompt offering to become the default .md viewer. macOS does
    /// not allow an app to set itself default programmatically, so we explain
    /// and offer to reveal a Markdown file for Get Info > Open With.
    @MainActor
    static func offerDefaultViewerIfNeeded() {
        let key = "hasOfferedDefaultViewer"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)

        let alert = NSAlert()
        alert.messageText = "Make sMD Editor the default app for Markdown?"
        alert.informativeText = """
        macOS only lets you pick the default app yourself: right-click any .md \
        file > Get Info > Open with: sMD Editor > Change All…  We can highlight a \
        Markdown file in Finder to get you started.
        """
        alert.addButton(withTitle: "Show me a .md")
        alert.addButton(withTitle: "Not now")
        if alert.runModal() == .alertFirstButtonReturn,
           let sample = Bundle.main.url(forResource: "sample", withExtension: "md") {
            NSWorkspace.shared.activateFileViewerSelecting([sample])
        }
    }
}

/// File-menu commands for the focused document, wired through `@FocusedValue`
/// so they appear in the menu bar and pick up keyboard shortcuts.
struct DocumentCommands: Commands {
    @FocusedValue(\.documentActions) private var actions

    private func setViewMode(_ mode: ViewMode) {
        UserDefaults.standard.set(mode.rawValue, forKey: "viewMode")
    }

    var body: some Commands {
        // Merge into the system's existing View menu instead of adding a second
        // "View" menu of our own.
        CommandGroup(after: .toolbar) {
            Button("Source") { setViewMode(.source) }
                .keyboardShortcut("1", modifiers: .command)
            Button("Split") { setViewMode(.split) }
                .keyboardShortcut("2", modifiers: .command)
            Button("Preview") { setViewMode(.preview) }
                .keyboardShortcut("3", modifiers: .command)
        }
        CommandGroup(after: .appSettings) {
            Button("Settings…") { actions?.openSettings() }
                .keyboardShortcut(",", modifiers: .command)
        }
        CommandGroup(after: .saveItem) {
            Button("Export as HTML…") { actions?.exportHTML() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(actions == nil)
            Button("Export as PDF…") { actions?.exportPDF() }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(actions == nil)
            Divider()
            Button("Print…") { actions?.printDoc() }
                .keyboardShortcut("p", modifiers: [.command])
                .disabled(actions == nil)
        }
    }
}
