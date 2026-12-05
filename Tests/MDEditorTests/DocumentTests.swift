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
    #expect(document.text.contains(text))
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