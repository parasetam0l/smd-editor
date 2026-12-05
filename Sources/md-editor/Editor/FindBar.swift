import SwiftUI

/// The find/replace strip overlaid on the source editor pane. One compact
/// row: query, case toggle, previous/next, match count, and — in replace
/// mode — the replacement field with Replace / Replace All.
struct FindBar: View {
    @ObservedObject var controller: FindController
    var theme: Theme
    @FocusState private var searchFocused: Bool

    private var palette: EditorPalette { EditorPalette.current(theme) }

    var body: some View {
        HStack(spacing: 6) {
            TextField("Find", text: $controller.query)
                .textFieldStyle(.plain)
                .font(.body)
                .foregroundStyle(Color(palette.text))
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

            if controller.isReplaceMode {
                TextField("Replace", text: $controller.replacement)
                    .textFieldStyle(.plain)
                    .font(.body)
                    .foregroundStyle(Color(palette.text))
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
        .frame(height: 36)
        .padding(.horizontal, 10)
        .background(Color(palette.background))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.primary.opacity(0.08))
                .frame(height: 1)
        }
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