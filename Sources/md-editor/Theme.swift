import AppKit

/// Appearance control for the editor and preview.
///
/// `.system` follows the Mac's appearance; `.light`/`.dark` force one.
enum Theme: String, CaseIterable, Identifiable, Codable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "Auto"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var systemImage: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    /// The AppKit appearance to force, or `nil` to follow the system.
    var appearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    /// Whether this theme resolves to dark right now.
    @MainActor
    var isDark: Bool {
        switch self {
        case .system:
            NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        case .light: false
        case .dark: true
        }
    }
}

/// Colors used by the source editor's syntax highlighting.
struct EditorPalette {
    let background: NSColor
    let text: NSColor
    let heading: NSColor
    let markup: NSColor
    let codeText: NSColor
    let codeBackground: NSColor
    let link: NSColor
    let quote: NSColor
    let listMarker: NSColor
    let selection: NSColor

    @MainActor
    static func current(_ theme: Theme) -> EditorPalette {
        theme.isDark ? .dark : .light
    }

    static let light = EditorPalette(
        background: NSColor(srgbRed: 1.00, green: 1.00, blue: 1.00, alpha: 1),
        text: NSColor(srgbRed: 0.13, green: 0.15, blue: 0.17, alpha: 1),
        heading: NSColor(srgbRed: 0.05, green: 0.31, blue: 0.61, alpha: 1),
        markup: NSColor(srgbRed: 0.42, green: 0.44, blue: 0.47, alpha: 1),
        codeText: NSColor(srgbRed: 0.70, green: 0.29, blue: 0.25, alpha: 1),
        codeBackground: NSColor(srgbRed: 0.95, green: 0.96, blue: 0.97, alpha: 1),
        link: NSColor(srgbRed: 0.00, green: 0.38, blue: 0.75, alpha: 1),
        quote: NSColor(srgbRed: 0.40, green: 0.45, blue: 0.50, alpha: 1),
        listMarker: NSColor(srgbRed: 0.00, green: 0.38, blue: 0.75, alpha: 1),
        selection: NSColor(srgbRed: 0.60, green: 0.75, blue: 0.95, alpha: 0.5)
    )

    static let dark = EditorPalette(
        background: NSColor(srgbRed: 0.090, green: 0.090, blue: 0.110, alpha: 1),
        text: NSColor(srgbRed: 0.89, green: 0.92, blue: 0.95, alpha: 1),
        heading: NSColor(srgbRed: 0.55, green: 0.72, blue: 0.95, alpha: 1),
        markup: NSColor(srgbRed: 0.52, green: 0.57, blue: 0.63, alpha: 1),
        codeText: NSColor(srgbRed: 0.87, green: 0.70, blue: 0.47, alpha: 1),
        codeBackground: NSColor(srgbRed: 0.12, green: 0.12, blue: 0.15, alpha: 1),
        link: NSColor(srgbRed: 0.47, green: 0.68, blue: 0.92, alpha: 1),
        quote: NSColor(srgbRed: 0.60, green: 0.65, blue: 0.70, alpha: 1),
        listMarker: NSColor(srgbRed: 0.47, green: 0.68, blue: 0.92, alpha: 1),
        selection: NSColor(srgbRed: 0.25, green: 0.40, blue: 0.60, alpha: 0.6)
    )
}
