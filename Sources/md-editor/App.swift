import SwiftUI
import AppKit

/// A normal (non-document) app: the menu bar, windows and open-file events are
/// ours, so nothing in a document system can spawn windows or open panels on
/// us at launch. SwiftUI is used only for the content views, hosted in
/// NSHostingView windows.
@main
struct MDEditorApp {
    @MainActor
    static func main() {
        // NSApplication.delegate is weak; keep the delegate alive ourselves.
        retainedDelegate = AppDelegate()
        let app = NSApplication.shared
        app.delegate = retainedDelegate
        app.run()
    }
}

@MainActor private var retainedDelegate: AppDelegate?

/// Owns app-level behavior: menu bar, open-file events, the welcome and
/// settings windows, and the window-chrome bookkeeping the document windows
/// inherit from.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate,
                        NSMenuDelegate, NSMenuItemValidation {
    /// The Open Recent submenu, rebuilt whenever it opens.
    var recentMenu: NSMenu?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSWindow.allowsAutomaticWindowTabbing = false
        MainActor.assumeIsolated {
            AppDelegate.shared = self
            AppDelegate.welcomeUserClosed = false
            // Open in the saved theme even before any document window exists.
            AppDelegate.applySavedTheme()
            AppDelegate.markAllWindowsNonRestorable()
            buildMenuBar()
            // Before the welcome gate: recovered buffers and a restored
            // session own the launch.
            DocumentWindowManager.shared.restoreRecoveredBuffers()
            restoreInterruptedSession()
            AppDelegate.maybeShowWelcome()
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
                AppDelegate.markKeyWindowNonRestorable()
                // A document taking focus means a future last-window-close
                // should be allowed to bring the welcome back; an open panel
                // or the settings window must not re-arm it or dismiss the
                // welcome behind them.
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
                      w !== AppDelegate.settingsWindow,
                      !AppDelegate.isPanelWindow(w) else { return }
                AppDelegate.saveDocFrame(w.frame)
            }
        }
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in
                // Let the window finish tearing down before deciding.
                try? await Task.sleep(nanoseconds: 50_000_000)
                AppDelegate.afterWindowTeardown()
            }
        }
        // A Finder launch delivers its open event around didFinishLaunching;
        // give it a beat so a Finder session never flashes the welcome.
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 500_000_000)
            if !AppDelegate.everOpenedFromFinder {
                AppDelegate.maybeShowWelcome()
            }
        }
        // Once, ask to become the default .md viewer (macOS requires the user
        // to confirm, so this offers guidance rather than forcing it).
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 800_000_000)
            AppDelegate.offerDefaultViewerIfNeeded()
        }
    }

    /// ⌘Q and the Quit menu item land here: every dirty document gets the
    /// same Save / Don't Save / Cancel guard window close uses, so quitting
    /// can no longer discard unsaved work.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        for controller in DocumentWindowManager.shared.controllers {
            guard controller.model.isDirty else { continue }
            if !controller.promptUnsaved() { return .terminateCancel }
        }
        return .terminateNow
    }

    /// Reopen the files that were open when a previous session ended
    /// without a clean quit (crash, force-quit, logout).
    private func restoreInterruptedSession() {
        let clean = UserDefaults.standard.bool(forKey: "sessionCleanExit")
        UserDefaults.standard.set(false, forKey: "sessionCleanExit")
        guard !clean else { return }
        for path in UserDefaults.standard.stringArray(forKey: "sessionURLs") ?? [] {
            guard FileManager.default.fileExists(atPath: path) else { continue }
            DocumentWindowManager.shared.open(url: URL(fileURLWithPath: path),
                                              origin: .welcome)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        UserDefaults.standard.set(true, forKey: "sessionCleanExit")
    }

    /// Finder double-click / "Open With" / default-viewer routing. These
    /// documents end the app when the last window closes, not the welcome.
    func application(_ sender: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            AppDelegate.everOpenedFromFinder = true
            for url in urls {
                DocumentWindowManager.shared.open(url: url, origin: .finder)
            }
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
                // Settings is not a document: with no other window, the
                // welcome has to come back rather than leaving the app with
                // zero windows.
                AppDelegate.maybeShowWelcome()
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

    // MARK: Menu bar

    func buildMenuBar() {
        let main = NSMenu()

        // App menu
        let appItem = main.addItem(withTitle: "sMarkdown Editor", action: nil, keyEquivalent: "")
        let appMenu = NSMenu(title: "sMarkdown Editor")
        appItem.submenu = appMenu
        appMenu.addItem(withTitle: "About sMarkdown Editor",
                        action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let updates = appMenu.addItem(withTitle: "Check for Updates…",
                                      action: #selector(AppUpdater.checkForUpdates(_:)),
                                      keyEquivalent: "")
        updates.target = AppUpdater.shared
        appMenu.addItem(.separator())
        let settings = appMenu.addItem(withTitle: "Settings…",
                                       action: #selector(AppDelegate.settingsMenu(_:)),
                                       keyEquivalent: ",")
        settings.target = AppDelegate.shared
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide sMarkdown Editor",
                        action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others",
                                         action: #selector(NSApplication.hideOtherApplications(_:)),
                                         keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All",
                        action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit sMarkdown Editor",
                        action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        // File menu
        let fileItem = main.addItem(withTitle: "File", action: nil, keyEquivalent: "")
        let file = NSMenu(title: "File")
        fileItem.submenu = file
        addItem(file, "New Markdown", #selector(AppDelegate.newDocumentMenu(_:)), "n")
        addItem(file, "Open…", #selector(AppDelegate.openDocumentMenu(_:)), "o")
        let recentItem = file.addItem(withTitle: "Open Recent", action: nil, keyEquivalent: "")
        let recent = NSMenu(title: "Open Recent")
        recentItem.submenu = recent
        recentMenu = recent
        recent.delegate = self
        file.addItem(.separator())
        addItem(file, "Close", #selector(AppDelegate.closeDocumentMenu(_:)), "w")
        addItem(file, "Save", #selector(AppDelegate.saveDocumentMenu(_:)), "s")
        let saveAs = file.addItem(withTitle: "Save As…",
                                  action: #selector(AppDelegate.saveDocumentAsMenu(_:)),
                                  keyEquivalent: "s")
        saveAs.keyEquivalentModifierMask = [.command, .shift]
        file.addItem(.separator())
        let exportHTML = file.addItem(withTitle: "Export as HTML…",
                                      action: #selector(AppDelegate.exportHTMLMenu(_:)),
                                      keyEquivalent: "e")
        exportHTML.keyEquivalentModifierMask = [.command, .shift]
        let exportPDF = file.addItem(withTitle: "Export as PDF…",
                                     action: #selector(AppDelegate.exportPDFMenu(_:)),
                                     keyEquivalent: "p")
        exportPDF.keyEquivalentModifierMask = [.command, .shift]
        file.addItem(.separator())
        addItem(file, "Print…", #selector(AppDelegate.printMenu(_:)), "p")

        // Edit menu: standard responder-chain actions for the text editor.
        let editItem = main.addItem(withTitle: "Edit", action: nil, keyEquivalent: "")
        let edit = NSMenu(title: "Edit")
        editItem.submenu = edit
        edit.addItem(withTitle: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: NSSelectorFromString("redo:"), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: NSSelectorFromString("cut:"), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: NSSelectorFromString("copy:"), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: NSSelectorFromString("paste:"), keyEquivalent: "v")
        edit.addItem(withTitle: "Delete", action: NSSelectorFromString("delete:"), keyEquivalent: "")
        edit.addItem(withTitle: "Select All", action: NSSelectorFromString("selectAll:"), keyEquivalent: "a")
        edit.addItem(.separator())

        // Find submenu: our own bar (the system NSTextFinder bar never
        // appears inside the embedded editor); actions go to the focused
        // window's FindController.
        let findItem = edit.addItem(withTitle: "Find", action: nil, keyEquivalent: "")
        let find = NSMenu(title: "Find")
        findItem.submenu = find
        addItem(find, "Find…", #selector(toggleFindMenu(_:)), "f")
        let replaceItem = addItem(find, "Replace…", #selector(toggleReplaceMenu(_:)), "f")
        replaceItem.keyEquivalentModifierMask = [.command, .option]
        addItem(find, "Find Next", #selector(findNextMenu(_:)), "g")
        let prevItem = addItem(find, "Find Previous", #selector(findPrevMenu(_:)), "g")
        prevItem.keyEquivalentModifierMask = [.command, .shift]

        // View menu: the source/split/preview modes, shared across windows.
        let viewItem = main.addItem(withTitle: "View", action: nil, keyEquivalent: "")
        let view = NSMenu(title: "View")
        viewItem.submenu = view
        for (index, mode) in ViewMode.allCases.enumerated() {
            let item = view.addItem(withTitle: mode.label,
                                    action: #selector(AppDelegate.setViewModeMenu(_:)),
                                    keyEquivalent: String(index + 1))
            item.tag = index
            item.target = AppDelegate.shared
        }

        // Window menu: the system appends the window list.
        let windowItem = main.addItem(withTitle: "Window", action: nil, keyEquivalent: "")
        let windowMenu = NSMenu(title: "Window")
        windowItem.submenu = windowMenu
        windowMenu.addItem(withTitle: "Minimize",
                           action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windowMenu

        NSApp.mainMenu = main
    }

    @discardableResult
    private func addItem(_ menu: NSMenu, _ title: String,
                         _ action: Selector, _ key: String) -> NSMenuItem {
        let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = .command
        item.target = AppDelegate.shared
        return item
    }

    // MARK: Menu actions

    @objc func settingsMenu(_ sender: Any?) {
        AppDelegate.showSettings()
    }

    @objc func newDocumentMenu(_ sender: Any?) {
        DocumentWindowManager.shared.newUntitled(origin: AppDelegate.defaultDocumentOrigin)
    }

    @objc func openDocumentMenu(_ sender: Any?) {
        DocumentWindowManager.shared.openDocumentPanel(origin: AppDelegate.defaultDocumentOrigin)
    }

    @objc func closeDocumentMenu(_ sender: Any?) {
        NSApp.keyWindow?.performClose(nil)
    }

    @objc func saveDocumentMenu(_ sender: Any?) {
        DocumentWindowManager.shared.focused?.saveDocument()
    }

    @objc func saveDocumentAsMenu(_ sender: Any?) {
        DocumentWindowManager.shared.focused?.saveDocumentAs()
    }

    @objc func exportHTMLMenu(_ sender: Any?) {
        withFocusedDocument { model, theme in
            Exporter.exportHTML(markdown: model.text, theme: theme,
                                suggestedName: baseName(model))
        }
    }

    @objc func exportPDFMenu(_ sender: Any?) {
        withFocusedDocument { model, theme in
            Exporter.exportPDF(markdown: model.text, theme: theme,
                               suggestedName: baseName(model))
        }
    }

    @objc func printMenu(_ sender: Any?) {
        withFocusedDocument { model, theme in
            Exporter.print(markdown: model.text, theme: theme)
        }
    }

    @objc func setViewModeMenu(_ sender: NSMenuItem) {
        let modes = ViewMode.allCases
        guard modes.indices.contains(sender.tag),
              let model = DocumentWindowManager.shared.focused?.model else { return }
        model.viewMode = modes[sender.tag]
        UserDefaults.standard.set(modes[sender.tag].rawValue, forKey: "viewMode")
    }

    @objc func openRecentMenu(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        DocumentWindowManager.shared.open(url: url, origin: AppDelegate.defaultDocumentOrigin)
    }

    // MARK: Find / replace

    @objc func toggleFindMenu(_ sender: Any?) {
        DocumentWindowManager.shared.focused?.find.show(replace: false)
    }

    @objc func toggleReplaceMenu(_ sender: Any?) {
        DocumentWindowManager.shared.focused?.find.show(replace: true)
    }

    @objc func findNextMenu(_ sender: Any?) {
        DocumentWindowManager.shared.focused?.find.nextMatch()
    }

    @objc func findPrevMenu(_ sender: Any?) {
        DocumentWindowManager.shared.focused?.find.previousMatch()
    }

    @objc func clearRecentsMenu(_ sender: Any?) {
        NSDocumentController.shared.clearRecentDocuments(sender)
    }

    private func withFocusedDocument(_ body: (MarkdownDocument, Theme) -> Void) {
        guard let model = DocumentWindowManager.shared.focused?.model else { return }
        let theme = Theme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "")
            ?? .system
        body(model, theme)
    }

    private func baseName(_ model: MarkdownDocument) -> String {
        model.fileURL?.deletingPathExtension().lastPathComponent ?? "document"
    }

    /// Open Recent is rebuilt whenever the menu opens, so it always matches
    /// the persisted recents list.
    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === recentMenu else { return }
        menu.removeAllItems()
        let urls = Array(NSDocumentController.shared.recentDocumentURLs.prefix(10))
        for url in urls {
            let item = menu.addItem(withTitle: url.deletingPathExtension().lastPathComponent,
                                    action: #selector(openRecentMenu(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
        }
        if !urls.isEmpty { menu.addItem(.separator()) }
        let clear = menu.addItem(withTitle: "Clear Menu",
                                 action: #selector(clearRecentsMenu(_:)), keyEquivalent: "")
        clear.target = self
    }

    /// Enable document actions only when a document window is focused, and
    /// check the active view mode.
    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(saveDocumentMenu(_:)), #selector(saveDocumentAsMenu(_:)),
             #selector(closeDocumentMenu(_:)), #selector(exportHTMLMenu(_:)),
             #selector(exportPDFMenu(_:)), #selector(printMenu(_:)):
            return DocumentWindowManager.shared.focused != nil
        case #selector(setViewModeMenu(_:)):
            let current = DocumentWindowManager.shared.focused?.model.viewMode ?? .split
            let index = ViewMode.allCases.firstIndex { $0 == current }
            menuItem.state = (index == menuItem.tag) ? .on : .off
            return true
        case #selector(toggleReplaceMenu(_:)):
            // Replace is a source/split affordance; preview mode is find-only.
            if let focused = DocumentWindowManager.shared.focused {
                return focused.model.viewMode != .preview
            }
            return false
        case #selector(toggleFindMenu(_:)), #selector(findNextMenu(_:)),
             #selector(findPrevMenu(_:)):
            return DocumentWindowManager.shared.focused != nil
        default:
            return true
        }
    }
}

@MainActor
extension AppDelegate {
    /// The live delegate instance, kept for menu targets and window delegates.
    static weak var shared: AppDelegate?

    /// Set once a Finder / open-file event arrives: such a session ends with
    /// the app instead of returning to the welcome.
    static var everOpenedFromFinder = false

    /// Origin for documents opened through the menus: Finder sessions stay
    /// Finder sessions, welcome sessions stay welcome sessions.
    static var defaultDocumentOrigin: DocumentOrigin {
        everOpenedFromFinder ? .finder : .welcome
    }

    /// Origin of the most recently closed document window.
    static var lastClosedDocumentOrigin: DocumentOrigin?

    /// After a window closes: with documents left, nothing to do; with the
    /// last document gone, a Finder-origin close quits the app outright and
    /// anything else brings the welcome back.
    static func afterWindowTeardown() {
        let hasDocumentWindow = NSApp.windows.contains { window in
            window !== welcomeWindow && window !== settingsWindow
                && window.isVisible && !isPanelWindow(window)
        }
        guard !hasDocumentWindow else { return }
        let origin = lastClosedDocumentOrigin
        lastClosedDocumentOrigin = nil
        if origin == .finder {
            NSApp.terminate(nil)
            return
        }
        maybeShowWelcome()
    }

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
        clearWelcomeFocus()
    }

    /// A new window hands keyboard focus to its first control, which paints a
    /// focus ring on New Markdown before anyone has touched the keyboard. Hand
    /// focus back to the window itself: Tab still walks into the controls in
    /// order, but nothing is focused on arrival.
    private static func clearWelcomeFocus() {
        guard let window = welcomeWindow else { return }
        window.makeFirstResponder(nil)
        // SwiftUI settles its own focus during the first layout pass, which
        // runs after the window is on screen, so clear once more behind it.
        DispatchQueue.main.async {
            guard let window = AppDelegate.welcomeWindow, window.isKeyWindow else { return }
            window.makeFirstResponder(nil)
        }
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
                && window !== settingsWindow
                && window.isVisible
                && !isPanelWindow(window)
        }
        if hasDocumentWindow { hideWelcome() } else { showWelcome() }
    }

    /// Open/save panel windows — in-process objects or their titled proxies.
    /// They must never count as "other" windows or dismiss the welcome.
    static func isPanelWindow(_ window: NSWindow) -> Bool {
        window is NSOpenPanel || window is NSSavePanel
            || window.title == "Open" || window.title == "Save"
    }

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

    // MARK: Settings window

    /// Settings lives in its own window; a SwiftUI sheet misbehaves when the
    /// welcome window is an AppKit-hosted NSHostingView.
    static var settingsWindow: NSWindow?

    static func showSettings() {
        if settingsWindow == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 440, height: 560),
                styleMask: [.titled, .closable],
                backing: .buffered, defer: false)
            win.title = "Settings"
            win.isReleasedWhenClosed = false
            win.contentView = NSHostingView(rootView: SettingsWindowView())
            win.center()
            // Closing it — Done or the red button — has to clear the reference,
            // or the next open would show a closed window.
            win.delegate = AppDelegate.shared
            settingsWindow = win
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    static func closeSettings() {
        settingsWindow?.close()
    }

    // MARK: Document window size memory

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
