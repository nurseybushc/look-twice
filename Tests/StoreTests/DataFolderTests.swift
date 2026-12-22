import Foundation
import LookTwiceCore
import Testing

@Suite struct DataFolderTests {
    private let parent: TemporaryFolder

    init() throws { parent = try TemporaryFolder() }

    @Test func folderIsMadeWhereItIsAskedForAndStaysOutOfBackups() throws {
        let folder = try DataFolder(in: parent.url.appending(components: "not", "there yet"))
        #expect(try isLeftOutOfBackups(folder.url))
        try fill(folder)
        #expect(try parent.contents().keys.allSatisfy { $0.hasPrefix("not/there yet/") })
    }

    /// An update that looked for other names would start with an empty queue, and forget an attempt that is still open.
    @Test func namesInTheFolderNeverChange() throws {
        try fill(DataFolder(in: parent.url))
        #expect(
            try parent.contents() == [
                "LookTwice/LookTwice.store": Data("store".utf8), "LookTwice/attempts.journal": Data("attempts".utf8),
                "LookTwice/copies.journal": Data("copies".utf8),
            ])
    }

    /// The system can drop the mark. This does not clear it to show that, because clearing and setting it at once can
    /// end either way.
    @Test func folderWithoutTheMarkGetsItAndKeepsItsFiles() throws {
        let url = parent.url.appending(component: "LookTwice", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Data("an open attempt".utf8).write(to: url.appending(component: "attempts.journal"))
        #expect(try !isLeftOutOfBackups(url))
        let files = try parent.contents()
        let folder = try DataFolder(in: parent.url)
        #expect(try isLeftOutOfBackups(folder.url))
        #expect(try Data(contentsOf: folder.attemptJournal) == Data("an open attempt".utf8))
        #expect(try parent.contents() == files)
    }

    @Test func folderThatCannotBeMadeIsAnError() throws {
        try Data().write(to: parent.url.appending(component: "LookTwice"))
        #expect(throws: (any Error).self) { try DataFolder(in: parent.url) }
    }

    private func fill(_ folder: DataFolder) throws {
        try Data("store".utf8).write(to: folder.store)
        try Data("attempts".utf8).write(to: folder.attemptJournal)
        try Data("copies".utf8).write(to: folder.copyJournal)
    }

    private func isLeftOutOfBackups(_ folder: URL) throws -> Bool {
        // A URL keeps the values it has read once, so ask with a new one.
        try URL(filePath: folder.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
    }
}
