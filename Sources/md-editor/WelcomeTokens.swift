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
}