import SwiftUI

/// Phase 1 placeholder: a plain source editor.
/// Phase 2 replaces the right pane with the rendered preview,
/// phase 3 swaps TextEditor for a highlighted NSTextView wrapper.
struct DocumentView: View {
    @Binding var document: MarkdownDocument

    var body: some View {
        TextEditor(text: $document.text)
            .font(.system(.body, design: .monospaced))
            .frame(minWidth: 480, minHeight: 320)
    }
}
