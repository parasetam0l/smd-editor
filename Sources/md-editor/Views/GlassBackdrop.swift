import SwiftUI

/// Liquid glass via the system modifier (macOS 26) — the same adaptive
/// material the toolbars use, with built-in light/dark adaptation and
/// accessibility fallbacks (reduce transparency, increased contrast).
///
/// Per Apple's materials guidance the glass stays in the functional layer
/// (chrome), never over scrolling content, and `cornerRadius: 0` fuses a
/// band flush with the chrome above it instead of floating a slab.
struct GlassBackdrop<Content: View>: View {
    /// Nil (the default) lets the system choose the glass shape, like the
    /// titlebar's tab controls; a value overrides it with a rectangle.
    var cornerRadius: CGFloat? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        Group {
            if let cornerRadius {
                content().glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
            } else {
                content().glassEffect(.regular)
            }
        }
    }
}