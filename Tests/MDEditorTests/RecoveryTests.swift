import Foundation
import Testing

@testable import md_editor

/// The recovery store is what stands between a crash and an unsaved buffer;
/// these lock in that a snapshot survives a round trip and that discarding it
/// really removes it.

@Test @MainActor func recoveryStoreRoundTripsAndDiscards() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("md-editor-recovery-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = RecoveryStore(directory: directory)
    #expect(store.pending().isEmpty)

    let snapshot = RecoverySnapshot(id: "one", path: "/tmp/a.md", text: "draft",
                                    savedText: "saved", wasRecovered: true,
                                    modified: Date())
    store.stage(snapshot)
    #expect(store.pending() == [snapshot])

    store.discard(id: "one")
    #expect(store.pending().isEmpty)
}

@Test @MainActor func stagingTheSameWindowReplacesItsSnapshot() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("md-editor-recovery-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = RecoveryStore(directory: directory)

    let first = RecoverySnapshot(id: "one", path: nil, text: "a", savedText: "",
                                 wasRecovered: false, modified: Date())
    let second = RecoverySnapshot(id: "one", path: nil, text: "ab", savedText: "",
                                  wasRecovered: false, modified: Date())
    store.stage(first)
    store.stage(second)

    #expect(store.pending() == [second])
}

@Test @MainActor func snapshotsArePrivateToTheUser() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("md-editor-recovery-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = RecoveryStore(directory: directory)
    let snapshot = RecoverySnapshot(id: "one", path: nil, text: "private",
                                    savedText: "", wasRecovered: false,
                                    modified: Date())
    store.stage(snapshot)
    // Staging is queued; reading back is the barrier that waits for it.
    _ = store.pending()

    let file = directory.appendingPathComponent("one.json")
    let attributes = try FileManager.default.attributesOfItem(atPath: file.path)
    let mode = attributes[.posixPermissions] as? NSNumber
    #expect(mode?.intValue == 0o600)
}
