import AppKit
import UniformTypeIdentifiers

/// Makes sMarkdown Editor the system's default app for Markdown files.
///
/// macOS 12+ exposes `NSWorkspace.setDefaultApplication(at:toOpen:)`. On
/// macOS 26.4+ the system shows its own confirmation dialog before applying
/// the change, so there is no need to send anyone to Get Info by hand.
enum DefaultMarkdownApp {
    /// The Markdown content type this app declares in Info.plist. Built from
    /// the identifier because `UTType.markdown`'s availability is unreliable.
    static var markdownType: UTType {
        UTType("net.daringfireball.markdown") ?? .plainText
    }

    /// Whether this app is currently the default handler for Markdown files.
    static var isDefault: Bool {
        guard let current = NSWorkspace.shared.urlForApplication(toOpen: markdownType),
              let currentID = Bundle(url: current)?.bundleIdentifier
        else { return false }
        return currentID == Bundle.main.bundleIdentifier
    }

    /// Asks macOS to make this app the default for Markdown. On macOS 26.4+
    /// the system prompts the user to confirm; the call returns once they do.
    @MainActor
    static func makeDefault() async {
        try? await NSWorkspace.shared.setDefaultApplication(
            at: Bundle.main.bundleURL,
            toOpen: markdownType
        )
    }
}