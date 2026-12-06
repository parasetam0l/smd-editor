import CoreGraphics

/// One type size for both panes: the editor's monospaced font and, derived
/// from it, the preview's page zoom — so a document reads at the same size in
/// source, split and preview instead of the two panes scaling apart.
///
/// The point size is what the user sets. The preview's zoom is that size over
/// the standard one, which keeps the stylesheet's own proportions intact: a
/// page zoom scales text, code blocks and images together.
enum TextSize {
    /// Persisted as a plain number by both the status bar and Settings, so an
    /// edit in one place lands in the other immediately.
    static let defaultsKey = "textSize"
    static let standard: CGFloat = 13
    static let minimum: CGFloat = 11
    static let maximum: CGFloat = 24
    static let step: CGFloat = 1

    static func clamped(_ size: CGFloat) -> CGFloat {
        min(maximum, max(minimum, size.rounded()))
    }

    static func increased(_ size: CGFloat) -> CGFloat { clamped(size + step) }

    static func decreased(_ size: CGFloat) -> CGFloat { clamped(size - step) }

    /// 1 at the standard size, so the page's CSS stays the frame of reference.
    static func previewZoom(for size: CGFloat) -> CGFloat {
        clamped(size) / standard
    }
}
