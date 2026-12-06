import SwiftUI
import AppKit

/// Shared design tokens for the welcome screen — and a starting point for
/// scaling the same language into the editor. Colors, spacing, radii and
/// shadows live here so the styling stays consistent and maintainable.
enum WelcomeTokens {
    enum Metric {
        static let panePadding: CGFloat = 22
        static let rowHPad: CGFloat = 12
        static let rowVPad: CGFloat = 9
        static let icon: CGFloat = 52
        static let tileIcon: CGFloat = 32
        static let buttonHeight: CGFloat = 34
        static let radius: CGFloat = 10
        static let radiusSmall: CGFloat = 7
        static let hairlineWidth: CGFloat = 1
        /// Content starts below the traffic-light titlebar band by this much.
        static let topClearance: CGFloat = 40
    }

    enum Motion {
        /// Snappy, calm transitions for hover / focus / drag-over.
        static let quick: Animation = .easeOut(duration: 0.15)
    }

    @MainActor static var isDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    /// Ultra-thin hairline: ~7% white in dark, ~8% black in light.
    @MainActor static var hairline: Color {
        isDark ? Color.white.opacity(0.07) : Color.black.opacity(0.08)
    }

    /// The outline of a quiet control. A divider hairline disappears around a
    /// button, so this is deliberately a touch stronger in both modes.
    @MainActor static var controlBorder: Color {
        isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.14)
    }

    /// A whisper lighter than the canvas for the identity (sidebar) pane.
    @MainActor static var sidebarFill: Color {
        isDark ? Color.white.opacity(0.025) : Color.black.opacity(0.02)
    }

    /// Soft translucent row hover / selection wash.
    @MainActor static var rowWash: Color {
        isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.05)
    }

    @MainActor static var elevation: Color {
        isDark ? .black.opacity(0.35) : .black.opacity(0.10)
    }

    /// The primary action's fill and label. White type is the design, and
    /// most accents (including the default blue, at 4.02:1) are a little too
    /// light for it, so the fill is darkened only as far as 4.5:1 requires —
    /// the hue and the accent identity stay. Accents that would need a heavy
    /// darkening to carry white (yellow, orange, green) keep their colour and
    /// take black type instead, which is how they are normally used.
    @MainActor static var accentButton: (fill: Color, label: Color) {
        let decision = accentButtonStyle(for: NSColor.controlAccentColor)
        return (Color(nsColor: decision.fill), decision.usesWhiteLabel ? .white : .black)
    }

    /// The rule behind `accentButton`, kept pure so a test can pin it: white
    /// type is the design, so a mid-tone accent is darkened just far enough
    /// for 4.5:1. Only an accent that would need a heavy darkening (yellow,
    /// orange, green) keeps its colour and takes black type.
    static func accentButtonStyle(for color: NSColor)
        -> (fill: NSColor, usesWhiteLabel: Bool) {
        guard let accent = color.usingColorSpace(.sRGB) else {
            return (color, true)
        }
        func linear(_ value: CGFloat) -> CGFloat {
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        func luminance(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGFloat {
            0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
        // White reaches 4.5:1 at or below this background luminance.
        let whiteFloor: CGFloat = 0.1833
        let base = luminance(accent.redComponent, accent.greenComponent, accent.blueComponent)
        if base <= whiteFloor { return (accent, true) }

        var factor: CGFloat = 1
        while factor > 0.30 {
            factor -= 0.02
            let value = luminance(accent.redComponent * factor,
                                  accent.greenComponent * factor,
                                  accent.blueComponent * factor)
            if value <= whiteFloor { break }
        }
        guard factor >= 0.72 else { return (accent, false) }

        let fill = NSColor(srgbRed: accent.redComponent * factor,
                           green: accent.greenComponent * factor,
                           blue: accent.blueComponent * factor,
                           alpha: 1)
        return (fill, true)
    }
}