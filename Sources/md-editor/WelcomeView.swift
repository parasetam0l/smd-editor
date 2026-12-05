import SwiftUI
import AppKit

/// The launch / no-document welcome screen: a hero pane on the left with the
/// brand and primary actions, a recent-documents list on the right, and a
/// status bar that mirrors the document window's.
struct WelcomeView: View {
    @State private var recentURLs: [URL] = []
    @AppStorage("theme") private var theme: Theme = .system
    @State private var syncEnabled = true
    @State private var showSettings = false

    private var documents: NSDocumentController { .shared }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                heroPane
                    .frame(width: 320)

                Divider()

                recentPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()
            statusBar
        }
        .frame(minWidth: 760, minHeight: 480)
        .sheet(isPresented: $showSettings) {
            SettingsView(theme: $theme, syncEnabled: $syncEnabled)
        }
        .onAppear(perform: refreshRecents)
    }

    // MARK: Left hero

    private var heroPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 40, height: 40)
                Text("sMarkdown Editor")
                    .font(.title2.weight(.semibold))
            }

            VStack(spacing: 10) {
                actionButton(title: "Open Markdown…", symbol: "folder",
                             shortcut: "⌘O", primary: true) {
                    documents.openDocument(nil)
                }
                actionButton(title: "New Markdown", symbol: "doc.badge.plus",
                             shortcut: "⌘N", primary: false) {
                    documents.newDocument(nil)
                }
            }
            .padding(.top, 24)

            Spacer()
        }
        // Extra top inset keeps content clear of the titlebar / traffic lights.
        .padding(.horizontal, 20)
        .padding(.top, 44)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Subtle glass sheen (view-level; window-level frosted glass crashes
        // on macOS 26).
        .background(
            LinearGradient(
                colors: [Color.white.opacity(0.05), Color.white.opacity(0)],
                startPoint: .top, endPoint: .center)
                .allowsHitTesting(false)
        )
    }

    private func actionButton(title: String, symbol: String, shortcut: String,
                              primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                Text(title)
                Spacer()
                Text(shortcut)
                    .foregroundStyle(primary ? AnyShapeStyle(.white.opacity(0.8))
                                             : AnyShapeStyle(.secondary))
            }
            .padding(.vertical, 9)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(primary ? Color.accentColor
                                  : Color(nsColor: .quaternarySystemFill))
            )
            .overlay {
                if !primary {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(cardBorder, lineWidth: 1)
                }
            }
            .shadow(color: cardShadow, radius: 8, y: 3)
            .foregroundStyle(primary ? .white : .primary)
        }
        .buttonStyle(.plain)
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
                    VStack(spacing: 8) {
                        ForEach(recentURLs, id: \.self) { url in
                            recentCard(url)
                        }
                    }
                }
            }
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 44)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func recentCard(_ url: URL) -> some View {
        Button {
            documents.openDocument(withContentsOf: url, display: true) { _, _, _ in }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "doc.text")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(width: 28)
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
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .quaternarySystemFill))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(cardBorder, lineWidth: 1)
            )
            .shadow(color: cardShadow, radius: 12, y: 4)
        }
        .buttonStyle(.plain)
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