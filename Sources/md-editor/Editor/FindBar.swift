import SwiftUI

/// The find/replace strip: a full-width liquid-glass band between the
/// titlebar and the content. One compact row: query, case toggle,
/// previous/next, match count, and — in replace mode — the replacement
/// field with Replace / Replace All.
struct FindBar: View {
    @ObservedObject var controller: FindController
    @FocusState private var searchFocused: Bool

    var body: some View {
        // Full-bleed, square corners: the band fuses with the titlebar
        // chrome above it instead of floating as an inset slab.
        GlassBackdrop(cornerRadius: 0) {
            HStack(spacing: 8) {
            TextField("Find", text: $controller.query)
                .textFieldStyle(.plain)
                .font(.body)
                .focused($searchFocused)
                .frame(minWidth: 60, maxWidth: 150)
                .onSubmit { controller.nextMatch() }
                .onChange(of: controller.query) { _, _ in controller.recompute() }

            caseButton

            Button(action: { controller.previousMatch() }) {
                Image(systemName: "chevron.up")
            }
            .help("Find Previous (⇧⌘G)")
            .disabled(controller.matchCount == 0)

            Button(action: { controller.nextMatch() }) {
                Image(systemName: "chevron.down")
            }
            .help("Find Next (⌘G)")
            .disabled(controller.matchCount == 0)

            if !controller.isReplaceMode {
                Text(countLabel)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 44, alignment: .leading)
            }

            if controller.isReplaceMode && controller.allowsReplace {
                TextField("Replace", text: $controller.replacement)
                    .textFieldStyle(.plain)
                    .font(.body)
                    .frame(minWidth: 60, maxWidth: 130)

                Button("Replace") { controller.replaceCurrent() }
                    .disabled(controller.matchCount == 0)
                Button("All") { controller.replaceAll() }
                    .disabled(controller.matchCount == 0)
            }

            Spacer(minLength: 0)

            Button(action: { controller.hide() }) {
                Image(systemName: "xmark")
            }
            .help("Close (Esc)")
            .keyboardShortcut(.cancelAction)
            }
            .font(.caption)
            .buttonStyle(.borderless)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 40)
        .onAppear { searchFocused = true }
    }

    private var caseButton: some View {
        Button(action: {
            controller.matchCase.toggle()
            controller.recompute()
        }) {
            Text("Aa")
                .font(.caption.weight(.semibold))
                .monospaced()
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(controller.matchCase
                              ? Color.accentColor.opacity(0.25) : .clear)
                )
        }
        .buttonStyle(.borderless)
        .help("Match case")
    }

    private var countLabel: String {
        guard controller.matchCount > 0 else {
            return controller.query.isEmpty ? "" : "No results"
        }
        return "\(controller.currentMatch)/\(controller.matchCount)"
    }
}