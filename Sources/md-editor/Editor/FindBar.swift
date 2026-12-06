import SwiftUI

/// The find/replace row: a liquid-glass query input with the count inside,
/// then glass segments for prev/next (joined), the case toggle and the
/// destructive close — the same component language as the titlebar's
/// segmented control. The replace group adds its own glass field and
/// washed action buttons.
struct FindBar: View {
    @ObservedObject var controller: FindController
    @FocusState private var searchFocused: Bool
    // Which prev/next segment is hovered/pressed; the pill's wash reads
    // these because the lens material covers anything drawn deeper.
    @State private var navHover: Int? = nil
    @State private var navPress: Int? = nil

    var body: some View {
        // The container merges the nearby glass lenses the way the system
        // toolbar merges its controls; the buttons use the system glass
        // button styles so they get the real interactive effects.
        GlassEffectContainer {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                // Liquid-glass input (system default shape, like the
                // titlebar's tab controls) with the count riding inside.
                GlassSearchField(placeholder: "Find",
                                 text: $controller.query,
                                 focused: $searchFocused,
                                 onSubmit: { controller.nextMatch() },
                                 onChange: { _ in controller.recompute() }) {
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

                // Prev/next directly after the input, as joined glass
                // segments - the same component language as the view-mode
                // control in the titlebar.
                navSegments

                caseButton

                if controller.isReplaceMode && controller.allowsReplace {
                    GlassSearchField(placeholder: "Replace",
                                     text: $controller.replacement,
                                     width: 120,
                                     showsMagnifier: false)
                    textButton("Replace", disabled: controller.matchCount == 0) {
                        controller.replaceCurrent()
                    }
                    textButton("All", disabled: controller.matchCount == 0) {
                        controller.replaceAll()
                    }
                }

                // The close control stays at the row's end whatever the
                // mode adds in front of it.
                closeButton

            }
            Spacer()
        }
        .frame(height: 44)
        .padding(.horizontal, 12)
        }
        .onAppear {
            // A beat after the bar slides in: claiming focus during the
            // insertion animation loses to the window's first responder.
            DispatchQueue.main.async { searchFocused = true }
        }
    }

    // MARK: Pieces

    /// Prev/next as one segmented pill: a single glass lens holding both
    /// chevrons with a hairline between them - the titlebar's segmented
    /// control in the find row. Two separate lenses merely touching read
    /// as a peanut, so the lens wraps the pair instead.
    private var navSegments: some View {
        HStack(spacing: 0) {
            segmentButton(0, "chevron.up", "Find Previous (⇧⌘G)",
                          disabled: controller.matchCount == 0) {
                controller.previousMatch()
            }
            Rectangle()
                .fill(WelcomeTokens.hairline)
                .frame(width: 1, height: 16)
            segmentButton(1, "chevron.down", "Find Next (⌘G)",
                          disabled: controller.matchCount == 0) {
                controller.nextMatch()
            }
        }
        // Same height as the query field's lens so the row reads as one
        // band of controls, like the titlebar's pill beside the traffic
        // lights. The lens stays inert: feedback lives in the segments, so
        // holding a click never flares the whole pill the way an
        // interactive glass does. The wash is drawn on this view, beside the
        // lens' own content: the glass material paints over anything drawn
        // by descendant views, so a wash inside a segment vanishes under
        // the pill. The clip keeps the cells inside the capsule's ends.
        .frame(height: 30)
        .overlay { navWash }
        .clipShape(Capsule())
        .glassEffect(Glass.regular, in: .capsule)
    }

    /// Per-segment hover/press wash for the joined pill, drawn beside the
    /// lens so the material cannot cover it.
    private var navWash: some View {
        HStack(spacing: 0) {
            navWashCell(0)
            Rectangle()
                .fill(.clear)
                .frame(width: 1)
            navWashCell(1)
        }
        .allowsHitTesting(false)
    }

    private func navWashCell(_ index: Int) -> some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(Color.primary.opacity(navFill(index)))
            .frame(width: 32)
            .animation(.easeOut(duration: 0.1), value: navFill(index))
    }

    private func navFill(_ index: Int) -> CGFloat {
        guard controller.matchCount > 0 else { return 0 }
        if navPress == index { return 0.22 }
        if navHover == index { return 0.08 }
        return 0
    }

    private func segmentButton(_ index: Int, _ symbol: String, _ help: String,
                               disabled: Bool,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .frame(width: 32, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressReporterStyle(index: index) { navPress = $0 })
        .modifier(NavHoverTracking(index: index, hover: $navHover))
        .disabled(disabled)
        // A disabled control that still looks armed reads as clickable; dim
        // it so the no-matches state is visible at a glance.
        .opacity(disabled ? 0.45 : 1)
        // Prev/next stay out of the Tab order: they have menu shortcuts
        // (⌘G / ⇧⌘G) and clicking them must not steal focus from the query
        // field. The toggles below remain focusable, so keyboard users can
        // reach every mode.
        .focusable(false)
        .accessibilityLabel(index == 0 ? "Previous match" : "Next match")
        .help(help)
    }

    /// Case toggle: the system glass button styles. Native hover/press
    /// feedback lives inside the material, so nothing flat sits over the
    /// blur; prominent glass carries the on state.
    private var caseButton: some View {
        Group {
            if controller.matchCase {
                caseButtonBody
                    .buttonStyle(.glassProminent)
            } else {
                caseButtonBody
                    .buttonStyle(.glass)
            }
        }
        .controlSize(.large)
        .accessibilityLabel("Match case")
        .accessibilityValue(controller.matchCase ? "On" : "Off")
        .accessibilityAddTraits(controller.matchCase ? .isSelected : [])
        .help("Match case")
    }

    private var caseButtonBody: some View {
        Button(action: {
            controller.matchCase.toggle()
            controller.recompute()
        }) {
            Text("Aa")
                .font(.body.weight(.semibold))
                .monospaced()
                // The system lens hugs its label plus ~12pt of style
                // padding; 18pt here lands the lens on the row's 30pt.
                .frame(height: 18)
        }
    }

    /// Close: neutral system glass button with a destructive red glyph.
    private var closeButton: some View {
        Button(action: { controller.hide() }) {
            Image(systemName: "xmark")
                .font(.body.weight(.semibold))
                .foregroundStyle(Color(.systemRed))
                // Same 18pt label box as Aa so both system lenses sit at
                // the row's 30pt.
                .frame(height: 18)
        }
        .buttonStyle(.glass)
        .controlSize(.large)
        .keyboardShortcut(.cancelAction)
        .accessibilityLabel("Close find bar")
        .help("Close (Esc)")
    }

    /// Replace/All: the same system glass lens as Aa and close, with the
    /// 18pt label box that lands the lens on the row's 30pt.
    private func textButton(_ title: String, disabled: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(title, action: action)
            .font(.body)
            .frame(height: 18)
            .buttonStyle(.glass)
            .controlSize(.large)
            .disabled(disabled)
    }

    private var countLabel: String {
        guard controller.matchCount > 0 else {
            return controller.query.isEmpty ? "" : "No results"
        }
        return "\(controller.currentMatch)/\(controller.matchCount)"
    }
}

/// Reports a button's pressed state outward; the joined prev/next pill draws
/// the fill itself, because the lens material covers anything a descendant
/// view draws.
private struct PressReporterStyle: ButtonStyle {
    let index: Int
    let onPress: (Int?) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .onChange(of: configuration.isPressed) { _, pressed in
                onPress(pressed ? index : nil)
            }
    }
}

/// Tracks which pill segment the pointer is over, for the pill's wash.
private struct NavHoverTracking: ViewModifier {
    let index: Int
    @Binding var hover: Int?
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .onContinuousHover { phase in
                guard isEnabled else {
                    if hover == index { hover = nil }
                    return
                }
                if case .active = phase {
                    hover = index
                } else if hover == index {
                    hover = nil
                }
            }
    }
}