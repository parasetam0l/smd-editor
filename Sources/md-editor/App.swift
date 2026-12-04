import SwiftUI

@main
struct MDEditorApp: App {
    var body: some Scene {
        DocumentGroup(newDocument: MarkdownDocument()) { configuration in
            DocumentView(document: configuration.$document, fileURL: configuration.fileURL)
        }
        .commands {
            DocumentCommands()
        }
    }
}

/// File-menu commands for the focused document, wired through `@FocusedValue`
/// so they appear in the menu bar and pick up keyboard shortcuts.
struct DocumentCommands: Commands {
    @FocusedValue(\.documentActions) private var actions

    var body: some Commands {
        CommandGroup(after: .saveItem) {
            Button("Export as HTML…") { actions?.exportHTML() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(actions == nil)
            Button("Export as PDF…") { actions?.exportPDF() }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(actions == nil)
            Divider()
            Button("Print…") { actions?.printDoc() }
                .keyboardShortcut("p", modifiers: [.command])
                .disabled(actions == nil)
        }
    }
}
