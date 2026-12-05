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
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        MainActor.assumeIsolated {
            AppDelegate.shared = self
            AppDelegate.launchTime = Date()
            AppDelegate.welcomeUserClosed = false
            // Open in the saved theme even before any document window exists.
            AppDelegate.applySavedTheme()
            AppDelegate.markAllWindowsNonRestorable()
            AppDelegate.configureWindowChrome()
        }
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in
                // If the welcome window itself took focus, leave it alone.
                guard let key = NSApp.keyWindow else { return }
                if key === AppDelegate.welcomeWindow {
                    // Re-assert in case the system re-created the titlebar
                    // backdrop views while the welcome was in the background.
                    AppDelegate.suppressTitlebarBackdrop(key)
                    return
                }
                // The launch open panel must never be seen: the instant it
                // takes key (before its appearance animation finishes) hide
                // and cancel it. Scoped to the first seconds after launch so
                // a deliberate panel opened later still works.
                if AppDelegate.isPanelWindow(key),
                   Date().timeIntervalSince(AppDelegate.launchTime) < 3 {
                    key.orderOut(nil)
                    AppDelegate.closeAutomaticOpenPanel()
                    return
                }
                AppDelegate.markKeyWindowNonRestorable()
                AppDelegate.configureWindowChrome()
                // A document taking focus means a future last-window-close
                // should be allowed to bring the welcome back; a stray launch
                // panel must not re-arm it or steal the welcome's place.
                // Settings taking focus must not dismiss the welcome behind
                // it; only a document focus does.
                if !AppDelegate.isPanelWindow(key), key !== AppDelegate.settingsWindow {
                    AppDelegate.hideWelcome()
                    AppDelegate.welcomeUserClosed = false
                }
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSWindow.didResizeNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in
                guard let w = NSApp.keyWindow,
                      w !== AppDelegate.welcomeWindow,
                      w !== AppDelegate.settingsWindow else { return }
                AppDelegate.saveDocFrame(w.frame)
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
            AppDelegate.applySavedTheme()
            AppDelegate.maybeShowWelcome()
            // The panel's app-side window attaches a beat after it spawns
            // (the service is async), so sweep again as it settles and make
            // sure nothing stacks on the welcome window.
            for delay in [600_000_000, 1_400_000_000, 3_000_000_000] {
                try? await Task.sleep(nanoseconds: UInt64(delay))
                AppDelegate.closeAutomaticOpenPanel()
            }
        }
        // Kill the launch open panel the instant it appears. Sweeps alone
        // leave a visible flash (the panel may not take key focus, and can
        // spawn between sweeps); a 10ms poll cancels it within one tick.
        Task { @MainActor in
            for _ in 0..<250 {
                if let panel = NSApp.windows.first(where: { AppDelegate.isPanelWindow($0) }) {
                    panel.orderOut(nil)
                    AppDelegate.closeAutomaticOpenPanel()
                    break
                }
                try? await Task.sleep(nanoseconds: 10_000_000)
            }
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
            MainActor.assumeIsolated {
                AppDelegate.welcomeUserClosed = false
                AppDelegate.maybeShowWelcome()
            }
        }
        return true
    }

    /// Closing the welcome with the red button dismisses it for good (until a
    /// document takes focus or the app relaunches) instead of re-opening it;
    /// with no other window left, the app quits rather than running headless.
    func windowWillClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            guard let closing = notification.object as? NSWindow else { return }
            // The settings window can be closed by its X button mid-modal
            // session; drop the reference so the next show recreates it.
            if closing === AppDelegate.settingsWindow {
                AppDelegate.settingsWindow = nil
                return
            }
            guard closing === AppDelegate.welcomeWindow else { return }
            AppDelegate.welcomeUserClosed = true
            AppDelegate.welcomeWindow = nil
            let otherWindow = NSApp.windows.contains { w in
                w !== closing && w.isVisible && !AppDelegate.isPanelWindow(w)
            }
            if !otherWindow {
                NSApp.terminate(nil)
            }
        }
    }
}

@MainActor
extension AppDelegate {
    /// The live delegate instance. `NSApp.delegate` is a SwiftUI wrapper that
    /// forwards lifecycle calls but cannot be cast back to this class, so we
    /// keep our own reference for wiring window delegates.
    static weak var shared: AppDelegate?
    /// Launch timestamp, used to scope the launch-panel suppression.
    static var launchTime = Date()

    /// Apply the saved theme to the whole app. Re-asserted at a few points
    /// because SwiftUI's scene setup can otherwise reset the appearance.
    static func applySavedTheme() {
        let theme = Theme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "")
            ?? .system
        NSApp.appearance = theme.appearance
    }

    static func markAllWindowsNonRestorable() {
        for window in NSApp.windows { window.isRestorable = false }
    }

    static func markKeyWindowNonRestorable() {
        for window in NSApp.windows where window.isKeyWindow { window.isRestorable = false }
    }

    // MARK: Welcome screen

    /// The single reusable welcome window (nil until first shown).
    static var welcomeWindow: NSWindow?
    /// Set when the user dismisses the welcome with the close button, so it is
    /// not immediately re-shown; cleared when a document takes focus or on
    /// launch / Dock-reopen.
    static var welcomeUserClosed = false

    static func showWelcome() {
        if welcomeWindow == nil {
            let content = NSSize(width: 720, height: 460)
            let win = NSWindow(
                contentRect: NSRect(origin: .zero, size: content),
                styleMask: [.titled, .closable, .miniaturizable],  // fixed: not resizable
                backing: .buffered, defer: false)
            win.title = "sMarkdown Editor"
            win.titleVisibility = .hidden  // the hero carries the brand
            win.isReleasedWhenClosed = false
            // Same titlebar treatment as the document windows: transparent and
            // full-size so the traffic lights sit on the window surface.
            win.titlebarAppearsTransparent = true
            win.titlebarSeparatorStyle = .none  // no system band under the lights
            win.styleMask.insert(.fullSizeContentView)
            win.backgroundColor = .windowBackgroundColor
            win.contentMinSize = content
            win.contentMaxSize = content
            win.contentView = NSHostingView(rootView: WelcomeView())
            win.center()
            win.delegate = AppDelegate.shared
            win.isMovableByWindowBackground = true
            suppressTitlebarBackdrop(win)
            // The titlebar views exist from window init, but re-assert once the
            // first display pass has run in case the system re-creates them.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                suppressTitlebarBackdrop(win)
            }
            welcomeWindow = win
        }
        applySavedTheme()
        welcomeWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func hideWelcome() {
        welcomeWindow?.orderOut(nil)
    }

    /// Show the welcome screen only when no document window is present and the
    /// user has not dismissed it.
    static func maybeShowWelcome() {
        guard !welcomeUserClosed else { return }
        let hasDocumentWindow = NSApp.windows.contains { window in
            window !== welcomeWindow
                && window.isVisible
                && !(window is NSOpenPanel)
                && !(window is NSSavePanel)
        }
        if hasDocumentWindow {
            hideWelcome()
        } else {
            // A launch-time open panel (spawned late by the async save-panel
            // service) must not stack on top of the welcome window.
            closeAutomaticOpenPanel()
            showWelcome()
        }
    }

    /// Open/save panel windows — in-process objects or their titled proxies.
    /// They must never count as "other" windows, receive window chrome, or
    /// reset the welcome-dismissed flag.
    static func isPanelWindow(_ window: NSWindow) -> Bool {
        window is NSOpenPanel || window is NSSavePanel
            || window.title == "Open" || window.title == "Save"
    }

    /// Dismiss an open/save panel that appeared without a user action.
    /// macOS 26 keeps an `NSTitlebarBackgroundView` / `_NSTitlebarDecorationView`
    /// over the top 32pt even with a transparent titlebar and no separator,
    /// tinting that band differently from the panes below it. Hide both so the
    /// pane backgrounds read as one continuous surface behind the traffic
    /// lights. The traffic lights live in `NSTitlebarView` and are untouched.
    static func suppressTitlebarBackdrop(_ win: NSWindow) {
        guard let start = win.contentView?.superview else { return }
        func walk(_ v: NSView) {
            let cls = NSStringFromClass(type(of: v))
            if cls.contains("TitlebarBackground") || cls.contains("TitlebarDecoration") {
                v.isHidden = true
            }
            for sub in v.subviews { walk(sub) }
        }
        walk(start)
    }

    static func closeAutomaticOpenPanel() {
        for window in NSApp.windows {
            guard window !== welcomeWindow, window !== settingsWindow else { continue }
            guard isPanelWindow(window) else { continue }
            // A live open panel ignores close(); cancel is its proper exit,
            // with close/orderOut as fallbacks for stubborn proxies.
            let cancel = Selector(("cancel:"))
            if window.responds(to: cancel) {
                _ = window.perform(cancel, with: nil)
            } else {
                window.close()
                if window.isVisible { window.orderOut(nil) }
            }
        }
    }

    // MARK: Settings window

    /// Settings lives in its own window; a SwiftUI sheet misbehaves when the
    /// welcome window is an AppKit-hosted NSHostingView.
    static var settingsWindow: NSWindow?

    static var settingsInModal = false

    static func showSettings() {
        if settingsWindow == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 440, height: 380),
                styleMask: [.titled, .closable],
                backing: .buffered, defer: false)
            win.title = "Settings"
            win.isReleasedWhenClosed = false
            win.contentView = NSHostingView(rootView: SettingsWindowView())
            win.center()
            settingsWindow = win
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        // App-modal: block the content behind until Done or the close button,
        // rather than leaving every other window clickable underneath.
        guard !settingsInModal, let win = settingsWindow else { return }
        settingsInModal = true
        NSApp.runModal(for: win)
        settingsInModal = false
    }

    static func closeSettings() {
        NSApp.stopModal()
        settingsWindow?.close()
        settingsWindow = nil
    }

    // MARK: Document window size memory

    static var didApplyDocFrame = false

    static func savedDocFrame() -> NSRect? {
        guard let a = UserDefaults.standard.array(forKey: "docWindowFrame") as? [Double],
              a.count == 4 else { return nil }
        return NSRect(x: a[0], y: a[1], width: a[2], height: a[3])
    }

    static func saveDocFrame(_ rect: NSRect) {
        UserDefaults.standard.set(
            [rect.origin.x, rect.origin.y, rect.size.width, rect.size.height],
            forKey: "docWindowFrame")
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
                guard window !== welcomeWindow, window !== settingsWindow,
                      !isPanelWindow(window), window.contentView != nil else { continue }
                // First document window this launch: restore the remembered
                // size, or fall back to a comfortable default rectangle.
                if !didApplyDocFrame {
                    if let saved = savedDocFrame(), saved.width > 200 {
                        window.setFrame(saved, display: true)
                    } else {
                        window.setContentSize(NSSize(width: 1000, height: 680))
                    }
                    didApplyDocFrame = true
                }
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
