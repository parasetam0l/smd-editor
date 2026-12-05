import SwiftUI

/// The find/replace row: a liquid-glass query input with the count inside,
/// then glass segments for prev/next (joined), the case toggle and the
/// destructive close — the same component language as the titlebar's
/// segmented control. The replace group adds its own glass field and
/// washed action buttons.
struct FindBar: View {
    @ObservedObject var controller: FindController
    @FocusState private var searchFocused: Bool
    @Namespace private var glassNamespace

    var body: some View {
        // The container merges the nearby glass lenses the way the system
        // toolbar merges its controls; the buttons use the system glass
        // button styles so they get the real interactive effects.
        GlassEffectContainer {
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
                                .lineLimit(1)
                                .fixedSize()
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

                closeButton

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

            }
            Spacer()
        }
        .frame(height: 44)
        .padding(.horizontal, 12)
        }
        .onAppear { searchFocused = true }
    }

    // MARK: Pieces

    /// Prev/next as two system glass buttons; the container merges them
    /// into one segmented instrument with the system's interactive effects.
    private var navSegments: some View {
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
    }

    private func segmentButton(_ symbol: String, _ help: String, disabled: Bool,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.caption)
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        // Union the pair so the two lenses render as one merged capsule,
        // like the titlebar's segmented control, while staying tappable.
        .glassEffectUnion(id: "findnav", namespace: glassNamespace)
        .disabled(disabled)
        .help(help)
    }

    /// Case toggle: prominent (tinted) glass when on, regular glass when off.
    private var caseButton: some View {
        Group {
            if controller.matchCase {
                Button(action: {
                    controller.matchCase.toggle()
                    controller.recompute()
                }) {
                    Text("Aa")
                        .font(.caption.weight(.semibold))
                        .monospaced()
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.glassProminent)
            } else {
                Button(action: {
                    controller.matchCase.toggle()
                    controller.recompute()
                }) {
                    Text("Aa")
                        .font(.caption.weight(.semibold))
                        .monospaced()
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.glass)
            }
        }
        .controlSize(.small)
        .help("Match case")
    }

    /// Close: neutral system glass button with a destructive red glyph -
    /// the tint fills the whole lens when used, which reads as a solid slab.
    private var closeButton: some View {
        Button(action: { controller.hide() }) {
            Image(systemName: "xmark")
                .font(.caption)
                .foregroundStyle(Color(.systemRed))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.glass)
        .controlSize(.small)
        .keyboardShortcut(.cancelAction)
        .help("Close (Esc)")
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