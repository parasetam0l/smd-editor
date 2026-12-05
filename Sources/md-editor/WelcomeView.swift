import SwiftUI
import AppKit

/// The launch / no-document welcome screen. A premium two-pane surface:
/// a hero (brand + primary actions) on the left over a soft accent glow, a
/// recent-documents list on the right, and a status bar mirroring the
/// document window.
struct WelcomeView: View {
    @State private var recentURLs: [URL] = []
    @AppStorage("theme") private var theme: Theme = .system
    @State private var syncEnabled = true
    @State private var showSettings = false
    @State private var hoveredRecent: URL?
    @State private var hoveredAction: String?

    private var documents: NSDocumentController { .shared }

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)

            // Depth: a soft accent glow top-left plus a gentle top sheen,
            // both full-bleed so the surface reads as one continuous plane.
            RadialGradient(
                colors: [Color.accentColor.opacity(0.13), Color.clear],
                center: .topLeading, startRadius: 0, endRadius: 560)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            LinearGradient(
                colors: [Color.white.opacity(0.05), Color.white.opacity(0)],
                startPoint: .top, endPoint: .center)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    heroPane
                        .frame(width: 340)

                    Divider()

                    recentPane
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                Divider()
                statusBar
            }
        }
        .frame(minWidth: 780, minHeight: 500)
        .sheet(isPresented: $showSettings) {
            SettingsView(theme: $theme, syncEnabled: $syncEnabled)
        }
        .onAppear(perform: refreshRecents)
    }

    // MARK: Left hero

    private var heroPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 52, height: 52)
                    .shadow(color: .black.opacity(0.4), radius: 10, y: 4)
                Text("sMarkdown Editor")
                    .font(.title.weight(.semibold))
                    .tracking(-0.5)
            }

            VStack(spacing: 10) {
                actionButton(id: "open", title: "Open Markdown…", symbol: "folder",
                             shortcut: "⌘O", primary: true) {
                    documents.openDocument(nil)
                }
                actionButton(id: "new", title: "New Markdown", symbol: "doc.badge.plus",
                             shortcut: "⌘N", primary: false) {
                    documents.newDocument(nil)
                }
            }
            .padding(.top, 28)

            Spacer()
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func actionButton(id: String, title: String, symbol: String,
                              shortcut: String, primary: Bool,
                              action: @escaping () -> Void) -> some View {
        let hovered = hoveredAction == id
        return Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                Text(title).fontWeight(.medium)
                Spacer()
                Text(shortcut)
                    .foregroundStyle(primary ? AnyShapeStyle(.white.opacity(0.85))
                                             : AnyShapeStyle(.secondary))
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(primary
                          ? Color.accentColor.opacity(hovered ? 1.0 : 0.92)
                          : Color(nsColor: .quaternarySystemFill).opacity(hovered ? 1.0 : 0.7))
            )
            // Inner top highlight so the control catches light like glass.
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        LinearGradient(colors: [Color.white.opacity(primary ? 0.35 : 0.12),
                                                Color.white.opacity(0)],
                                       startPoint: .top, endPoint: .center),
                        lineWidth: 1)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(cardBorder.opacity(primary ? 0 : 1), lineWidth: 1)
            )
            .shadow(color: primary ? Color.accentColor.opacity(hovered ? 0.45 : 0.3)
                                   : cardShadow,
                    radius: 10, y: 4)
            .foregroundStyle(primary ? .white : .primary)
        }
        .buttonStyle(.plain)
        .onHover { hoveredAction = $0 ? id : (hoveredAction == id ? nil : hoveredAction) }
    }

    // MARK: Right recents

    private var recentPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Recent documents")
                .font(.headline)

            if recentURLs.isEmpty {
                Text("No recent documents")
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(recentURLs, id: \.self) { url in
                            recentCard(url)
                        }
                    }
                }
            }
            Spacer()
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func recentCard(_ url: URL) -> some View {
        let hovered = hoveredRecent == url
        return Button {
            documents.openDocument(withContentsOf: url, display: true) { _, _, _ in }
        } label: {
            HStack(spacing: 12) {
                // Tinted icon tile.
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.accentColor.opacity(hovered ? 0.22 : 0.12))
                    .frame(width: 34, height: 34)
                    .overlay(
                        Image(systemName: "doc.text")
                            .font(.system(size: 15))
                            .foregroundStyle(Color.accentColor.opacity(hovered ? 1 : 0.85))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(url.deletingPathExtension().lastPathComponent)
                        .fontWeight(.medium)
                    Text(url.deletingLastPathComponent().path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                Image(systemName: "arrow.up.right")
                    .foregroundStyle(hovered ? Color.accentColor : Color.secondary)
                    .offset(x: hovered ? 2 : 0, y: hovered ? -2 : 0)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .quaternarySystemFill).opacity(hovered ? 1 : 0.6))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(hovered ? Color.accentColor.opacity(0.5) : cardBorder,
                                  lineWidth: 1)
            )
            .shadow(color: cardShadow, radius: hovered ? 14 : 8, y: hovered ? 6 : 3)
        }
        .buttonStyle(.plain)
        .onHover { hoveredRecent = $0 ? url : (hoveredRecent == url ? nil : hoveredRecent) }
    }

    // MARK: Bottom bar (mirrors the document window's status bar)

    private var statusBar: some View {
        HStack {
            Text("sMarkdown Editor 1.0.0")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button { showSettings = true } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }

    private func refreshRecents() {
        recentURLs = Array(documents.recentDocumentURLs.prefix(8))
    }

    // MARK: - Chrome colors (match DocumentView)

    @MainActor private var isDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    @MainActor private var cardBorder: Color {
        isDark
            ? Color(.sRGB, red: 0.22, green: 0.22, blue: 0.27, opacity: 1)
            : Color(.sRGB, red: 0.80, green: 0.80, blue: 0.84, opacity: 1)
    }

    @MainActor private var cardShadow: Color {
        isDark ? .black.opacity(0.45) : .black.opacity(0.12)
    }
}