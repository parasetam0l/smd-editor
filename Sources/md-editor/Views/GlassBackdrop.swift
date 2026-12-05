import SwiftUI
import AppKit

/// macOS 26 liquid glass: embeds SwiftUI content in a real glass effect —
/// the same material the system renders in toolbars and the segmented view
/// control — so custom chrome (find bar, search field) matches the system
/// glass instead of a flat fill.
struct GlassBackdrop<Content: View>: NSViewRepresentable {
    var cornerRadius: CGFloat = 10
    @ViewBuilder var content: () -> Content

    func makeNSView(context: Context) -> NSGlassEffectView {
        let glass = NSGlassEffectView()
        glass.cornerRadius = cornerRadius
        glass.contentView = context.coordinator.host
        return glass
    }

    func updateNSView(_ nsView: NSGlassEffectView, context: Context) {
        context.coordinator.host.rootView = AnyView(content())
    }

    func makeCoordinator() -> Coordinator { Coordinator(content: content) }

    @MainActor
    final class Coordinator {
        let host: NSHostingView<AnyView>
        init(content: () -> Content) {
            host = NSHostingView(rootView: AnyView(content()))
        }
    }
}