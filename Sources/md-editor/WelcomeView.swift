import SwiftUI
import AppKit

/// The launch / no-document welcome screen: a hero pane on the left with the
/// brand and primary actions, and a recent-documents list on the right.
struct WelcomeView: View {
    @State private var recentURLs: [URL] = []

    private var documents: NSDocumentController { .shared }

    var body: some View {
        HStack(spacing: 0) {
            heroPane
                .frame(width: 320)
                .padding(28)

            Divider()

            recentPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(28)
        }
        .frame(minWidth: 760, minHeight: 480)
        // Keep content clear of the transparent full-size titlebar.
        .padding(.top, 36)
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

            Spacer()

            Text("Write in\nMarkdown.")
                .font(.system(size: 40, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)

            Text("Edit and preview side by side,\nthen export to HTML or PDF.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 10)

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
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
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
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(primary ? Color.accentColor
                                  : Color(nsColor: .quaternarySystemFill))
            )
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