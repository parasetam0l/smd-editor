import SwiftUI

/// Actions the focused document can perform. Published via `@FocusedValue` so
/// File-menu commands and keyboard shortcuts can reach the current document
/// without a global singleton.
struct DocumentActions {
    var exportHTML: () -> Void
    var exportPDF: () -> Void
    var printDoc: () -> Void
    var openSettings: () -> Void
}

private struct DocumentActionsKey: FocusedValueKey {
    typealias Value = DocumentActions
}

extension FocusedValues {
    var documentActions: DocumentActions? {
        get { self[DocumentActionsKey.self] }
        set { self[DocumentActionsKey.self] = newValue }
    }
}
