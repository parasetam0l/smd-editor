import Darwin
import Foundation
import Testing

@testable import md_editor

/// The save path must never destroy a file it did not read. These lock in the
/// cases a production-readiness recheck reproduced: an external rewrite in
/// another encoding overwritten without a word, and a short Latin-1 file
/// misread as UTF-16 and changed by a save with no edits.

private func temporaryFile(_ bytes: Data) throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("md-editor-test-\(UUID().uuidString).md")
    try bytes.write(to: url)
    return url
}

private func extendedAttribute(_ name: String, at url: URL) -> Data? {
    let size = getxattr(url.path, name, nil, 0, 0, 0)
    guard size > 0 else { return nil }
    var buffer = [UInt8](repeating: 0, count: size)
    let read = buffer.withUnsafeMutableBytes {
        getxattr(url.path, name, $0.baseAddress, size, 0, 0)
    }
    guard read > 0 else { return nil }
    return Data(buffer[0..<read])
}

private func utf16LE(_ string: String) throws -> Data {
    let payload = try #require(string.data(using: .utf16LittleEndian))
    return Data([0xFF, 0xFE]) + payload
}

@Test @MainActor func shortLatin1FileSurvivesAnUneditedSave() throws {
    let bytes = Data([0xE9, 0x20, 0xFF, 0x41])
    let url = try temporaryFile(bytes)
    defer { try? FileManager.default.removeItem(at: url) }

    let document = try MarkdownDocument.open(url: url)
    #expect(document.isDirty == false)
    #expect(!document.text.contains("\u{FFFD}"))

    try document.save()

    #expect(try Data(contentsOf: url) == bytes)
}

@Test @MainActor func utf16FileIsReadOnlyWhenItsBomSaysSo() throws {
    let text = "héllo — ünïcode"
    let bytes = try utf16LE(text)
    let url = try temporaryFile(bytes)
    defer { try? FileManager.default.removeItem(at: url) }

    let document = try MarkdownDocument.open(url: url)
    #expect(document.fileEncoding == .utf16LittleEndian)
    #expect(document.text == text)
    // The mark is remembered, not left in the buffer as an invisible
    // character the reader can delete.
    #expect(!document.text.hasPrefix("\u{FEFF}"))
    #expect(document.isDirty == false)
    #expect(document.hasExternalChanges() == false)

    try document.save()

    #expect(try Data(contentsOf: url) == bytes)
}

@Test @MainActor func externalRewriteInAnotherEncodingIsAConflict() throws {
    let url = try temporaryFile(Data("first".utf8))
    defer { try? FileManager.default.removeItem(at: url) }
    let document = try MarkdownDocument.open(url: url)
    #expect(document.hasExternalChanges() == false)

    // Not decodable as the encoding the buffer opened with, which is exactly
    // the case that used to read as "nothing changed".
    try utf16LE("sécond").write(to: url)

    #expect(document.hasExternalChanges() == true)
}

@Test @MainActor func missingFileCountsAsAConflict() throws {
    let url = try temporaryFile(Data("first".utf8))
    let document = try MarkdownDocument.open(url: url)

    try FileManager.default.removeItem(at: url)

    #expect(document.hasExternalChanges() == true)
}

@Test @MainActor func utf8BomSurvivesAnUneditedSave() throws {
    var bytes = Data([0xEF, 0xBB, 0xBF])
    bytes.append(contentsOf: Data("héllo".utf8))
    let url = try temporaryFile(bytes)
    defer { try? FileManager.default.removeItem(at: url) }

    let document = try MarkdownDocument.open(url: url)
    try document.save()

    #expect(try Data(contentsOf: url) == bytes)
}

@Test @MainActor func savingThroughASymlinkWritesItsTarget() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("md-editor-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let target = directory.appendingPathComponent("target.md")
    try Data("first".utf8).write(to: target)
    let link = directory.appendingPathComponent("link.md")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
    defer { try? FileManager.default.removeItem(at: directory) }

    let document = try MarkdownDocument.open(url: link)
    document.text = "second"
    try document.save()

    // An atomic save renames over the path, which would replace the link with
    // a regular file and leave the target holding the old text.
    #expect(try Data(contentsOf: target) == Data("second".utf8))
    #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: link.path)) != nil)
}

@Test @MainActor func savingOurOwnWriteIsNotAConflict() throws {
    let url = try temporaryFile(Data("first".utf8))
    defer { try? FileManager.default.removeItem(at: url) }
    let document = try MarkdownDocument.open(url: url)

    document.text = "sécond — edited"
    #expect(document.hasExternalChanges() == false)

    try document.save()

    #expect(document.hasExternalChanges() == false)
    #expect(try Data(contentsOf: url) == Data(document.text.utf8))
}

// MARK: - Opening a file that is not a document

@Test @MainActor func binaryFileIsRefused() throws {
    let bytes = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x01])
    let url = try temporaryFile(bytes)
    defer { try? FileManager.default.removeItem(at: url) }

    #expect(throws: MarkdownDocumentError.self) {
        try MarkdownDocument.open(url: url)
    }
}

@Test @MainActor func oversizedFileIsRefusedBeforeItIsRead() throws {
    let url = try temporaryFile(Data("12345678".utf8))
    defer { try? FileManager.default.removeItem(at: url) }

    #expect(throws: MarkdownDocumentError.self) {
        try MarkdownDocument.open(url: url, maximumSize: 4)
    }
}

@Test @MainActor func directoryIsRefused() throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("md-editor-dir-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    #expect(throws: MarkdownDocumentError.self) {
        try MarkdownDocument.open(url: directory)
    }
}

// MARK: - A save does not re-permission the file it writes

@Test @MainActor func savingKeepsTheFilesPermissions() throws {
    let url = try temporaryFile(Data("first".utf8))
    defer { try? FileManager.default.removeItem(at: url) }
    try FileManager.default.setAttributes([.posixPermissions: 0o600],
                                          ofItemAtPath: url.path)

    let document = try MarkdownDocument.open(url: url)
    document.text = "second"
    try document.save()

    let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
    let mode = attributes[.posixPermissions] as? NSNumber
    #expect(mode?.intValue == 0o600)
    #expect(try Data(contentsOf: url) == Data("second".utf8))
}

@Test @MainActor func savingKeepsExtendedAttributes() throws {
    let url = try temporaryFile(Data("first".utf8))
    defer { try? FileManager.default.removeItem(at: url) }
    let name = "user.smdeditor.test"
    let value = Data("kept".utf8)
    value.withUnsafeBytes { buffer in
        _ = setxattr(url.path, name, buffer.baseAddress, buffer.count, 0, 0)
    }

    let document = try MarkdownDocument.open(url: url)
    document.text = "second"
    try document.save()

    #expect(extendedAttribute(name, at: url) == value)
}

// MARK: - Save As must not move the buffer's encoding until it succeeds

@Test @MainActor func failedSaveAsLeavesTheBufferOnItsOwnFileAndEncoding() throws {
    let source = try temporaryFile(Data("plain".utf8))
    let target = try temporaryFile(Data([0xE9, 0x20, 0x41])) // Latin-1, not UTF-8
    defer {
        try? FileManager.default.removeItem(at: source)
        try? FileManager.default.removeItem(at: target)
    }
    let document = try MarkdownDocument.open(url: source)
    #expect(document.fileEncoding == .utf8)
    #expect(document.fileURL == source)

    // An em dash has no Latin-1 representation, so writing to the Latin-1
    // target must fail rather than silently degrade the text.
    document.text = "em dash — not Latin-1"

    #expect(throws: (any Error).self) {
        try document.saveAs(target)
    }
    #expect(document.fileEncoding == .utf8)
    #expect(document.fileURL == source)
    #expect(try Data(contentsOf: target) == Data([0xE9, 0x20, 0x41]))
}
