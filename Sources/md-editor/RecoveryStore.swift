import Foundation

/// One dirty buffer written to disk, so a crash, force-quit or logout cannot
/// discard it. The snapshot is keyed by the window that owns it: the window
/// keeps rewriting the same file while it stays open, and removes it once the
/// buffer is saved or the user chooses to discard.
struct RecoverySnapshot: Codable, Equatable, Sendable {
    var id: String
    /// Where the buffer came from, or nil for an untitled document.
    var path: String?
    var text: String
    /// The text the buffer considered saved, so a restored window can tell
    /// whether the file on disk still differs from what was being edited.
    var savedText: String
    var wasRecovered: Bool
    var modified: Date
}

/// Persists those snapshots under Application Support, one JSON file per open
/// window. Writes are atomic and the files are mode 0600: they hold whatever
/// the user was typing, which may be private.
///
/// Every file operation runs on one serial queue. That keeps a 32 MB encode
/// off the main actor, and — more importantly — makes `discard` wait for any
/// write already in flight, so a snapshot cannot land after the user threw
/// the buffer away and resurrect it on the next launch.
final class RecoveryStore: @unchecked Sendable {
    static let shared = RecoveryStore()

    private let directory: URL
    private let fileManager: FileManager
    private let queue = DispatchQueue(label: "com.smarkdowneditor.recovery", qos: .utility)

    init(directory: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        self.directory = directory ?? Self.defaultDirectory(fileManager: fileManager)
    }

    static func defaultDirectory(fileManager: FileManager = .default) -> URL {
        let support = (try? fileManager.url(for: .applicationSupportDirectory,
                                            in: .userDomainMask,
                                            appropriateFor: nil,
                                            create: true)) ?? fileManager.temporaryDirectory
        return support
            .appendingPathComponent("sMarkdown Editor", isDirectory: true)
            .appendingPathComponent("Recovery", isDirectory: true)
    }

    /// Queues a snapshot. Recovery is best effort: a failure here must never
    /// interrupt editing, so it is dropped rather than surfaced.
    func stage(_ snapshot: RecoverySnapshot) {
        let directory = directory
        queue.async {
            let fileManager = FileManager.default
            do {
                try fileManager.createDirectory(at: directory,
                                                withIntermediateDirectories: true)
                let data = try JSONEncoder().encode(snapshot)
                let url = directory.appendingPathComponent("\(snapshot.id).json",
                                                           isDirectory: false)
                try data.write(to: url, options: .atomic)
                try? fileManager.setAttributes([.posixPermissions: 0o600],
                                               ofItemAtPath: url.path)
            } catch {
                // Nothing to do: the in-memory buffer is still authoritative.
            }
        }
    }

    /// Removes a snapshot, after any write already queued for it. Synchronous
    /// on purpose: the caller is about to close the window, and a later write
    /// must not be able to undo this.
    func discard(id: String) {
        let url = fileURL(for: id)
        queue.sync {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Every snapshot left by a previous session, oldest first.
    func pending() -> [RecoverySnapshot] {
        queue.sync {
            guard let urls = try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
            ) else { return [] }
            return urls
                .filter { $0.pathExtension == "json" }
                .compactMap { url in
                    guard let data = try? Data(contentsOf: url),
                          let snapshot = try? JSONDecoder().decode(RecoverySnapshot.self,
                                                                   from: data)
                    else { return nil }
                    return snapshot
                }
                .sorted { $0.modified < $1.modified }
        }
    }

    func removeAll() {
        let directory = directory
        queue.sync {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    private func fileURL(for id: String) -> URL {
        directory.appendingPathComponent("\(id).json", isDirectory: false)
    }
}
