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
                // If the welcome window itself took focus, leave it alone.
                if NSApp.keyWindow === AppDelegate.welcomeWindow { return }
                AppDelegate.markKeyWindowNonRestorable()
                AppDelegate.configureWindowChrome()
                AppDelegate.hideWelcome()
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in
                // Let the window finish tearing down before deciding.
                try? await Task.sleep(nanoseconds: 50_000_000)
                AppDelegate.maybeShowWelcome()
            }
        }
        // DocumentGroup also opens a blank "Untitled" window at launch; when a
        // real document window is present, drop the stray empty one and any
        // automatic open panel, then show the welcome screen if nothing else.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 400_000_000)
            AppDelegate.closeStrayUntitledWindowIfNeeded()
            AppDelegate.closeAutomaticOpenPanel()
            AppDelegate.maybeShowWelcome()
        }
        // Once, ask to become the default .md viewer (macOS requires the user
        // to confirm, so this offers guidance rather than forcing it).
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            AppDelegate.offerDefaultViewerIfNeeded()
        }
    }

    /// A Dock-click / reopen with no visible windows brings the welcome back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            MainActor.assumeIsolated { AppDelegate.maybeShowWelcome() }
        }
        return true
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

    // MARK: Welcome screen

    /// The single reusable welcome window (nil until first shown).
    static var welcomeWindow: NSWindow?

    static func showWelcome() {
        if welcomeWindow == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 820, height: 520),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered, defer: false)
            win.title = "sMarkdown Editor"
            win.titleVisibility = .hidden  // the hero carries the brand
            win.isReleasedWhenClosed = false
            // Same titlebar treatment as the document windows: transparent and
            // full-size so the traffic lights sit on the window surface.
            win.titlebarAppearsTransparent = true
            win.styleMask.insert(.fullSizeContentView)
            win.backgroundColor = .windowBackgroundColor
            win.contentView = NSHostingView(rootView: WelcomeView())
            win.center()
            welcomeWindow = win
        }
        welcomeWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func hideWelcome() {
        welcomeWindow?.orderOut(nil)
    }

    /// Show the welcome screen only when no document window is present.
    static func maybeShowWelcome() {
        let hasDocumentWindow = NSApp.windows.contains { window in
            window !== welcomeWindow
                && window.isVisible
                && !(window is NSOpenPanel)
                && !(window is NSSavePanel)
        }
        if hasDocumentWindow { hideWelcome() } else { showWelcome() }
    }

    /// Dismiss an open/save panel that appeared without a user action.
    static func closeAutomaticOpenPanel() {
        for window in NSApp.windows where window is NSOpenPanel || window is NSSavePanel {
            window.close()
        }
    }



    /// Opaque window with a transparent, full-size titlebar and a unified
    /// toolbar; the solid theme background keeps the surface from showing
    /// through.
    ///
    /// macOS 26 raises an EXC_BREAKPOINT trap when a window's style mask is
    /// mutated re-entrantly during the launch/display cycle, so the work is
    /// deferred to the next run-loop turn and already-set masks are skipped.
    static func configureWindowChrome() {
        Task { @MainActor in
            for window in NSApp.windows {
                guard window !== welcomeWindow, window.contentView != nil else { continue }
                if !window.styleMask.contains(.fullSizeContentView) {
                    window.styleMask.insert(.fullSizeContentView)
                }
                window.titlebarAppearsTransparent = true
                // Solid, theme-aware backdrop. An earlier frosted look cleared
                // the window and wrapped it in a behindWindow NSVisualEffectView,
                // but on macOS 26 reparenting the SwiftUI content into that view
                // breaks a system remote view and traps (EXC_BREAKPOINT in
                // ViewBridge); clearing it without the effect left the window
                // fully transparent. A solid background is stable and opaque.
                window.isOpaque = true
                window.backgroundColor = .windowBackgroundColor
            }
        }
    }

    static func closeStrayUntitledWindowIfNeeded() {
        guard NSApp.windows.contains(where: { $0.title != "Untitled" }) else { return }
        for window in NSApp.windows where window.title == "Untitled" {
            window.close()
        }
    }

    /// One-time prompt offering to become the default .md viewer. macOS 12+
    /// lets an app *ask* to be made default via NSWorkspace; on macOS 26.4+
    /// the system shows its own confirmation dialog, so one tap is enough.
    @MainActor
    static func offerDefaultViewerIfNeeded() {
        let key = "hasOfferedDefaultViewer"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        // Nothing to offer if we already are the default.
        guard !DefaultMarkdownApp.isDefault else { return }

        let alert = NSAlert()
        alert.messageText = "Make sMarkdown Editor the default app for Markdown?"
        alert.informativeText = """
        sMarkdown Editor can open .md files by default. macOS will ask you to \
        confirm. You can change this later in Settings.
        """
        alert.addButton(withTitle: "Make default")
        alert.addButton(withTitle: "Not now")
        if alert.runModal() == .alertFirstButtonReturn {
            Task { @MainActor in
                await DefaultMarkdownApp.makeDefault()
            }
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
