import SwiftUI

/// The find/replace widget: one recessed container holding the whole
/// instrument — query field, case toggle, previous/next, count, and (in
/// replace mode) the replacement field with its actions — with the close
/// button adjacent at the trailing end instead of marooned at the window
/// edge. Groups are separated by hairlines, the way a unified control
/// reads on a toolbar.
struct FindBar: View {
    @ObservedObject var controller: FindController
    @FocusState private var searchFocused: Bool

    var body: some View {
        RecessedField(height: 32, horizontalPadding: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Find", text: $controller.query)
                        .textFieldStyle(.plain)
                        .font(.body)
                        .focused($searchFocused)
                        .frame(minWidth: 80, maxWidth: 180)
                        .onSubmit { controller.nextMatch() }
                        .onChange(of: controller.query) { _, _ in controller.recompute() }
                }
                .padding(.leading, 10)

                groupDivider

                caseButton

                iconButton("chevron.up", "Find Previous (⇧⌘G)",
                           disabled: controller.matchCount == 0) {
                    controller.previousMatch()
                }
                iconButton("chevron.down", "Find Next (⌘G)",
                           disabled: controller.matchCount == 0) {
                    controller.nextMatch()
                }

                Text(countLabel)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 40, alignment: .leading)
                    .padding(.trailing, 6)

                if controller.isReplaceMode && controller.allowsReplace {
                    groupDivider
                    TextField("Replace", text: $controller.replacement)
                        .textFieldStyle(.plain)
                        .font(.body)
                        .frame(width: 120)
                        .padding(.leading, 8)
                    textButton("Replace", disabled: controller.matchCount == 0) {
                        controller.replaceCurrent()
                    }
                    textButton("All", disabled: controller.matchCount == 0) {
                        controller.replaceAll()
                    }
                }

                groupDivider

                iconButton("xmark", "Close (Esc)", disabled: false) {
                    controller.hide()
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .frame(height: 44)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .onAppear { searchFocused = true }
    }

    // MARK: Pieces

    private var groupDivider: some View {
        Divider()
            .frame(height: 16)
            .overlay(WelcomeTokens.hairline)
    }

    private var caseButton: some View {
        Button(action: {
            controller.matchCase.toggle()
            controller.recompute()
        }) {
            Text("Aa")
                .font(.caption.weight(.semibold))
                .monospaced()
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(controller.matchCase
                              ? Color.accentColor.opacity(0.25) : .clear)
                )
        }
        .buttonStyle(.borderless)
        .help("Match case")
    }

    private func iconButton(_ symbol: String, _ help: String, disabled: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.caption)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(disabled ? Color.secondary.opacity(0.5) : Color.primary)
        .disabled(disabled)
        .help(help)
    }

    private func textButton(_ title: String, disabled: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.caption)
            .buttonStyle(.borderless)
            .disabled(disabled)
            .padding(.horizontal, 6)
    }

    private var countLabel: String {
        guard controller.matchCount > 0 else {
            return controller.query.isEmpty ? "" : "No results"
        }
        return "\(controller.currentMatch)/\(controller.matchCount)"
    }
}