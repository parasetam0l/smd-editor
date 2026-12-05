import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// The launch / no-document welcome screen: a vibrant identity pane on the
/// left, a quiet recent-documents canvas on the right, hairline dividers.
/// The whole window is a silent drop target for .md files.
struct WelcomeView: View {
    @State private var items: [URL] = []
    @State private var pinned: [URL] = []
    @State private var query = ""
    @State private var hovered: URL?
    @State private var selected: URL?
    @State private var hoveredAction: String?

    private var documents: NSDocumentController { .shared }

    /// Recents ordered by pins first, then filtered by the search query.
    private var filtered: [URL] {
        let ordered = pinned + items.filter { !pinned.contains($0) }
        guard !query.isEmpty else { return ordered }
        return ordered.filter {
            $0.deletingPathExtension().lastPathComponent
                .localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // The base plane must reach y=0: where it stops, the window's
                // full-size NSVisualEffectView shows through and tints the
                // titlebar band differently from the panes below.
                Color(nsColor: .windowBackgroundColor)
                    .ignoresSafeArea()
                backgroundGlow

                HStack(spacing: 0) {
                    sidebar
                        .frame(width: max(280, geo.size.width * 0.39))
                    hairline(.vertical)
                    recents
                }
                // Full-bleed: the pane fill and the divider run under the
                // titlebar so the surface stays continuous with the window
                // controls; each pane pads its content below them.
                .ignoresSafeArea()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // The entire window accepts .md drops, with no visible indicator.
        .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    DispatchQueue.main.async {
                        DocumentWindowManager.shared.open(url: url, origin: .welcome)
                    }
                }
            }
            return true
        }
        .onAppear(perform: reload)
    }

    // MARK: Background (restrained glow + sheen, one continuous plane)

    private var backgroundGlow: some View {
        // Only a localized radial glow: a top-to-center sheen ramp read as a
        // separate "titlebar band" against the content on real displays.
        RadialGradient(
            colors: [Color.accentColor.opacity(0.07), Color.clear],
            center: .topLeading, startRadius: 0, endRadius: 480)
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }

    private func hairline(_ axis: Axis) -> some View {
        Rectangle()
            .fill(WelcomeTokens.hairline)
            .frame(width: axis == .vertical ? WelcomeTokens.Metric.hairlineWidth : nil,
                   height: axis == .horizontal ? WelcomeTokens.Metric.hairlineWidth : nil)
    }

    // MARK: Left identity pane

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: WelcomeTokens.Metric.icon, height: WelcomeTokens.Metric.icon)
                    .overlay(
                        RoundedRectangle(cornerRadius: WelcomeTokens.Metric.radius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0)],
                                               startPoint: .top, endPoint: .center),
                                lineWidth: 1))
                    .shadow(color: WelcomeTokens.elevation, radius: 12, y: 5)
                VStack(alignment: .leading, spacing: 3) {
                    Text("sMarkdown Editor")
                        .font(.title3.weight(.semibold))
                        .tracking(-0.4)
                    Text("v1.0.0")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().strokeBorder(WelcomeTokens.hairline, lineWidth: 1))
                }
            }

            VStack(spacing: 8) {
                actionButton(id: "new", title: "New Markdown", symbol: "doc.badge.plus",
                             shortcut: "⌘N", primary: true) {
                    DocumentWindowManager.shared.newUntitled(origin: .welcome)
                }
                actionButton(id: "open", title: "Open Markdown…", symbol: "folder",
                             shortcut: "⌘O", primary: false) {
                    DocumentWindowManager.shared.openDocumentPanel(origin: .welcome)
                }
            }
            .padding(.top, 24)

            Spacer()

            actionButton(id: "settings", title: "Settings", symbol: "gearshape",
                         shortcut: "⌘,", primary: false) {
                AppDelegate.showSettings()
            }
        }
        .padding(.horizontal, WelcomeTokens.Metric.panePadding)
        .padding(.top, WelcomeTokens.Metric.topClearance)
        .padding(.bottom, WelcomeTokens.Metric.panePadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(WelcomeTokens.sidebarFill)
    }

    private func actionButton(id: String, title: String, symbol: String,
                              shortcut: String, primary: Bool,
                              action: @escaping () -> Void) -> some View {
        let hot = hoveredAction == id
        return Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                Text(title).fontWeight(.medium)
                Spacer()
                keycap(shortcut)
            }
            .frame(height: WelcomeTokens.Metric.buttonHeight)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: WelcomeTokens.Metric.radius, style: .continuous)
                    .fill(primary
                          ? Color.accentColor.opacity(hot ? 1 : 0.92)
                          : WelcomeTokens.rowWash.opacity(hot ? 1 : 0.55)))
            .overlay(
                RoundedRectangle(cornerRadius: WelcomeTokens.Metric.radius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [.white.opacity(primary ? 0.30 : 0.10),
                                                .white.opacity(0)],
                                       startPoint: .top, endPoint: .center),
                        lineWidth: 1))
            .shadow(color: WelcomeTokens.elevation, radius: 6, y: 2)
            .foregroundStyle(primary ? .white : .primary)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()  // no focus-ring blur around the control
        .onHover { hoveredAction = $0 ? id : (hoveredAction == id ? nil : hoveredAction) }
    }

    private func keycap(_ text: String) -> some View {
        Text(text)
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(WelcomeTokens.hairline, lineWidth: 1))
    }

    // MARK: Right recents canvas

    private var recents: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text("Recent Documents")
                    .font(.headline)
                Spacer()
                searchField
            }

            if filtered.isEmpty {
                Text(query.isEmpty ? "No recent documents" : "No matches")
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(filtered, id: \.self) { url in
                            row(url)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, WelcomeTokens.Metric.panePadding)
        .padding(.top, WelcomeTokens.Metric.topClearance)
        .padding(.bottom, WelcomeTokens.Metric.panePadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .focusable()
        .focusEffectDisabled()  // keyboard nav without a visible focus ring
        .onKeyPress(.upArrow) { move(-1); return .handled }
        .onKeyPress(.downArrow) { move(1); return .handled }
        .onKeyPress(.return) {
            if let selected { open(selected) }
            return .handled
        }
    }

    private var searchField: some View {
        // Recessed like the system's search fields: darker than the canvas
        // in dark mode (glass brightens, which reads as a raised slab),
        // moderate radius, hairline border, and roomy vertical padding so
        // the placeholder never crowds the edges.
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("Search", text: $query)
                .textFieldStyle(.plain)
                .font(.callout)
                .frame(width: 130)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: WelcomeTokens.Metric.radiusSmall, style: .continuous)
                .fill(insetFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: WelcomeTokens.Metric.radiusSmall, style: .continuous)
                .strokeBorder(WelcomeTokens.hairline, lineWidth: 1)
        )
    }

    /// Recessed fill: darker than the canvas in dark mode, a whisper of
    /// black in light — the direction system search fields sink in.
    @MainActor private var insetFill: Color {
        WelcomeTokens.isDark ? Color.black.opacity(0.22) : Color.black.opacity(0.04)
    }

    private func row(_ url: URL) -> some View {
        let isHover = hovered == url
        let isSel = selected == url
        return Button {
            open(url)
        } label: {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: WelcomeTokens.Metric.radiusSmall, style: .continuous)
                    .fill(Color.accentColor.opacity(isHover || isSel ? 0.20 : 0.10))
                    .frame(width: WelcomeTokens.Metric.tileIcon, height: WelcomeTokens.Metric.tileIcon)
                    .overlay(
                        Image(systemName: "doc.text")
                            .font(.system(size: 14))
                            .foregroundStyle(Color.accentColor.opacity(isHover || isSel ? 1 : 0.8)))

                VStack(alignment: .leading, spacing: 1) {
                    Text(url.deletingPathExtension().lastPathComponent)
                        .fontWeight(.medium)
                    Text(shortPath(url.deletingLastPathComponent().path))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                if isHover {
                    microActions(url)
                } else {
                    Text(relative(modified(url)))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, WelcomeTokens.Metric.rowHPad)
            .padding(.vertical, WelcomeTokens.Metric.rowVPad)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: WelcomeTokens.Metric.radiusSmall, style: .continuous)
                    .fill(isHover || isSel ? WelcomeTokens.rowWash : Color.clear))
            .overlay(alignment: .leading) {
                if isSel {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(Color.accentColor)
                        .padding(.vertical, 6)
                        .frame(width: 3)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .onHover { hovered = $0 ? url : (hovered == url ? nil : hovered) }
        .animation(WelcomeTokens.Motion.quick, value: hovered)
        .animation(WelcomeTokens.Motion.quick, value: selected)
    }

    private func microActions(_ url: URL) -> some View {
        HStack(spacing: 4) {
            microButton("pin", "Pin to top") {
                if !pinned.contains(url) { pinned.insert(url, at: 0) }
            }
            microButton("folder", "Reveal in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
            microButton("xmark", "Remove from list") {
                items.removeAll { $0 == url }
                pinned.removeAll { $0 == url }
            }
        }
        .transition(.opacity)
    }

    private func microButton(_ symbol: String, _ help: String,
                             _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .focusEffectDisabled()
        .help(help)
    }

    // MARK: Data / helpers

    private func reload() {
        let recents = Array(documents.recentDocumentURLs.prefix(20))
        items = pinned.filter { recents.contains($0) } + recents.filter { !pinned.contains($0) }
        if let sel = selected, !filtered.contains(sel) { selected = nil }
    }

    private func open(_ url: URL) {
        DocumentWindowManager.shared.open(url: url, origin: .welcome)
    }

    private func move(_ delta: Int) {
        let list = filtered
        guard !list.isEmpty else { return }
        let idx = selected.flatMap { list.firstIndex(of: $0) }
        let next = idx.map { $0 + delta } ?? 0
        selected = list[min(max(next, 0), list.count - 1)]
    }

    private func modified(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            ?? .distantPast
    }

    private func shortPath(_ path: String) -> String {
        let home = NSHomeDirectory()
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }

    private func relative(_ date: Date) -> String {
        guard date != .distantPast else { return "" }
        let secs = Int(date.timeIntervalSinceNow)
        if secs > -60 { return "now" }
        if secs > -3600 { return "\((-secs) / 60)m ago" }
        if secs > -86400 { return "\((-secs) / 3600)h ago" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}

/// Hosts the Settings pane in its own window (a sheet misbehaves when the
/// welcome window is an AppKit-hosted NSHostingView).
struct SettingsWindowView: View {
    @AppStorage("theme") private var theme: Theme = .system
    @AppStorage("syncEnabled") private var syncEnabled = true

    var body: some View {
        SettingsView(theme: $theme, syncEnabled: $syncEnabled) {
            AppDelegate.closeSettings()
        }
        // Apply the theme app-wide, like the document sheet does: with only
        // the welcome open, nothing else would repaint the app.
        .onAppear { NSApp.appearance = theme.appearance }
        .onChange(of: theme) { _, newValue in NSApp.appearance = newValue.appearance }
    }
}