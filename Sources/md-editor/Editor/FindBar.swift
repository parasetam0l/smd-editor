import SwiftUI

/// The find/replace row: the query input is a standalone recessed field —
/// the same pill as the welcome search, input only — and the controls are
/// separate buttons beside it (case toggle, previous/next, count, replace
/// group, close), each with a proper washed button shape so they read as
/// controls, not as glyphs trapped inside the text field.
struct FindBar: View {
    @ObservedObject var controller: FindController
    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                // Liquid-glass input (system default shape, like the
                // titlebar's tab controls) with the count riding inside.
                GlassBackdrop {
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("Find", text: $controller.query)
                            .textFieldStyle(.plain)
                            .font(.body)
                            .focused($searchFocused)
                            .frame(width: 160)
                            .onSubmit { controller.nextMatch() }
                            .onChange(of: controller.query) { _, _ in
                                controller.recompute()
                            }
                        if !controller.query.isEmpty {
                            Text(countLabel)
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .padding(.trailing, 4)
                        }
                    }
                    .padding(.horizontal, 10)
                    // Height belongs inside the glass so the lens shape is
                    // exactly this tall; framing outside left the lens at
                    // the content's natural height inside a stretched box.
                    .frame(height: 30)
                }

                // Prev/next directly after the input, as joined glass
                // segments - the same component language as the view-mode
                // control in the titlebar.
                navSegments

                caseButton

                if controller.isReplaceMode && controller.allowsReplace {
                    GlassBackdrop {
                        TextField("Replace", text: $controller.replacement)
                            .textFieldStyle(.plain)
                            .font(.body)
                            .frame(width: 120)
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                    }
                    textButton("Replace", disabled: controller.matchCount == 0) {
                        controller.replaceCurrent()
                    }
                    textButton("All", disabled: controller.matchCount == 0) {
                        controller.replaceAll()
                    }
                }

                iconButton("xmark", "Close (Esc)", disabled: false) {
                    controller.hide()
                }
                .keyboardShortcut(.cancelAction)
            }
            Spacer()
        }
        .frame(height: 44)
        .padding(.horizontal, 12)
        .onAppear { searchFocused = true }
    }

    // MARK: Pieces

    /// Prev/next as two joined segments inside one glass capsule.
    private var navSegments: some View {
        GlassBackdrop {
            HStack(spacing: 0) {
                segmentButton("chevron.up", "Find Previous (⇧⌘G)",
                              disabled: controller.matchCount == 0) {
                    controller.previousMatch()
                }
                Rectangle()
                    .fill(WelcomeTokens.hairline)
                    .frame(width: 1, height: 16)
                segmentButton("chevron.down", "Find Next (⌘G)",
                              disabled: controller.matchCount == 0) {
                    controller.nextMatch()
                }
            }
            .frame(height: 30)
        }
    }

    private func segmentButton(_ symbol: String, _ help: String, disabled: Bool,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.caption)
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .foregroundStyle(disabled ? Color.secondary.opacity(0.5) : Color.primary)
        .disabled(disabled)
        .help(help)
    }

    private var caseButton: some View {
        Button(action: {
            controller.matchCase.toggle()
            controller.recompute()
        }) {
            Text("Aa")
                .font(.caption.weight(.semibold))
                .monospaced()
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(wash(active: controller.matchCase))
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
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(wash(active: false))
                )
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
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(wash(active: false))
            )
            .buttonStyle(.borderless)
            .disabled(disabled)
    }

    /// The app's soft wash for resting control surfaces; accent when on.
    @MainActor private func wash(active: Bool) -> Color {
        active ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.08)
    }

    private var countLabel: String {
        guard controller.matchCount > 0 else {
            return controller.query.isEmpty ? "" : "No results"
        }
        return "\(controller.currentMatch)/\(controller.matchCount)"
    }
}