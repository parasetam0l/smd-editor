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
        MainActor.assumeIsolated { AppDelegate.markAllWindowsNonRestorable() }
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in AppDelegate.markKeyWindowNonRestorable() }
        }
        // DocumentGroup also opens a blank "Untitled" window at launch; when a
        // real document window is present, drop the stray empty one.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            AppDelegate.closeStrayUntitledWindowIfNeeded()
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

    static func closeStrayUntitledWindowIfNeeded() {
        guard NSApp.windows.contains(where: { $0.title != "Untitled" }) else { return }
        for window in NSApp.windows where window.title == "Untitled" {
            window.close()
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
            Divider()
            Button("Appearance: Auto") { UserDefaults.standard.set("system", forKey: "theme") }
            Button("Appearance: Light") { UserDefaults.standard.set("light", forKey: "theme") }
            Button("Appearance: Dark") { UserDefaults.standard.set("dark", forKey: "theme") }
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
