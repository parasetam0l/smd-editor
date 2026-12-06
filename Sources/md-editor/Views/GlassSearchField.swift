import SwiftUI

/// The liquid-glass query input shared by the find bar and the welcome
/// screen's recents filter: magnifier glyph, plain field and an optional
/// trailing slot (the find count rides inside the lens). The lens is
/// exactly as tall as the find row's other lenses so both surfaces speak
/// one component language.
struct GlassSearchField<Trailing: View>: View {
    var placeholder: String
    @Binding var text: String
    var width: CGFloat = 160
    var showsMagnifier: Bool = true
    var focused: FocusState<Bool>.Binding? = nil
    var onSubmit: (() -> Void)? = nil
    var onChange: ((String) -> Void)? = nil
    @ViewBuilder var trailing: () -> Trailing

    init(placeholder: String,
         text: Binding<String>,
         width: CGFloat = 160,
         showsMagnifier: Bool = true,
         focused: FocusState<Bool>.Binding? = nil,
         onSubmit: (() -> Void)? = nil,
         onChange: ((String) -> Void)? = nil,
         @ViewBuilder trailing: @escaping () -> Trailing = { EmptyView() }) {
        self.placeholder = placeholder
        self._text = text
        self.width = width
        self.showsMagnifier = showsMagnifier
        self.focused = focused
        self.onSubmit = onSubmit
        self.onChange = onChange
        self.trailing = trailing
    }

    var body: some View {
        GlassBackdrop {
            HStack(spacing: 6) {
                if showsMagnifier {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                field
                trailing()
            }
            .padding(.horizontal, 10)
            // Height belongs inside the glass so the lens shape is exactly
            // this tall; framing outside left the lens at the content's
            // natural height inside a stretched box.
            .frame(height: 30)
        }
    }

    @ViewBuilder private var field: some View {
        if let focused {
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.body)
                .frame(width: width)
                .accessibilityLabel(Text(placeholder))
                .focused(focused)
                .onSubmit { onSubmit?() }
                .onChange(of: text) { _, newValue in onChange?(newValue) }
        } else {
            TextField(placeholder, text: $text)
                .textFieldStyle(.plain)
                .font(.body)
                .frame(width: width)
                .accessibilityLabel(Text(placeholder))
                .onSubmit { onSubmit?() }
                .onChange(of: text) { _, newValue in onChange?(newValue) }
        }
    }
}