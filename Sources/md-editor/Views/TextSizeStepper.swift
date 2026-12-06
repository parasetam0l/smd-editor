import SwiftUI

/// The A− / A+ pair that sets the document text size, plus a Reset that only
/// appears once the size leaves the default. The status bar and Settings share
/// this one control, so the two cannot drift apart.
struct TextSizeStepper: View {
    @Binding var size: Double
    var style: Style = .compact

    /// Where the control is drawn, and therefore how loud it is.
    enum Style {
        /// Status bar: quiet glyphs that fill only on hover.
        case compact
        /// Settings: the dialog's own button language.
        case control
    }

    private var isDefaultSize: Bool {
        abs(size - Double(TextSize.standard)) < 0.01
    }

    var body: some View {
        HStack(spacing: style == .control ? 8 : 4) {
            // Left of the pair, so the corner's geometry never moves: A− and
            // A+ keep their place and Reset grows outward from them.
            if !isDefaultSize {
                resetButton
            }
            HStack(spacing: style == .control ? 4 : 1) {
                sizeButton(title: "A−", help: "Smaller text",
                           isEnabled: size > Double(TextSize.minimum)) {
                    size = Double(TextSize.decreased(CGFloat(size)))
                }
                sizeButton(title: "A+", help: "Larger text",
                           isEnabled: size < Double(TextSize.maximum)) {
                    size = Double(TextSize.increased(CGFloat(size)))
                }
            }
        }
    }

    @ViewBuilder
    private func sizeButton(title: String, help: String, isEnabled: Bool,
                            action: @escaping () -> Void) -> some View {
        switch style {
        case .compact:
            CompactSizeButton(title: title, help: help,
                              isEnabled: isEnabled, action: action)
        case .control:
            Button(title, action: action)
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(!isEnabled)
                .help(help)
                .accessibilityLabel(help)
        }
    }

    /// Only offered when there is something to undo, and drawn at the local
    /// weight so it never competes with the pair it sits beside.
    @ViewBuilder
    private var resetButton: some View {
        if style == .control {
            Button("Reset") { size = Double(TextSize.standard) }
                .buttonStyle(.glass)
                .controlSize(.small)
                .help("Back to the default text size")
                .accessibilityLabel("Reset text size")
        } else {
            Button("Reset") { size = Double(TextSize.standard) }
                .buttonStyle(.plain)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .help("Back to the default text size")
                .accessibilityLabel("Reset text size")
        }
    }
}

/// One half of the compact pair: a glyph that stays chrome-free until hovered,
/// since the status bar has no other buttons to anchor a border against.
private struct CompactSizeButton: View {
    let title: String
    let help: String
    let isEnabled: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                .frame(width: 26, height: 18)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.primary.opacity(isHovering && isEnabled ? 0.09 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .opacity(isEnabled ? 1 : 0.35)
        .disabled(!isEnabled)
        .onHover { isHovering = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
