import Bench
import Foundation
import LookTwiceCore
import Testing

@Suite struct FileJournalTests {
    private let folder: TemporaryFolder
    private let file: URL
    private let journal: FileJournal

    init() throws {
        folder = try TemporaryFolder()
        file = folder.url.appending(component: "test.journal")
        journal = FileJournal(file: file)
    }

    // MARK: What is on disk

    @Test func entryIsOnDiskWhenAppendReturns() throws {
        try journal.append(entry("one"))
        #expect(try FileJournal(file: file).read() == [entry("one")])
        try journal.append(entry("two"))
        #expect(try FileJournal(file: file).read() == [entry("one"), entry("two")])
        #expect(try Data(contentsOf: file) == Data("one\ntwo\n".utf8))
    }

    @Test func logThatWasNeverWrittenIsEmpty() throws {
        #expect(try journal.read().isEmpty)
        #expect(try folder.contents().isEmpty)
    }

    @Test func emptiedLogIsEmptyAndTakesEntries() throws {
        try journal.append(entry("one"))
        try journal.replace(with: [])
        #expect(try journal.read().isEmpty)
        try journal.append(entry("two"))
        #expect(try journal.read() == [entry("two")])
    }

    @Test func firstEntryMakesTheFolder() throws {
        let deep = FileJournal(file: folder.url.appending(components: "a", "b", "deep.journal"))
        try deep.append(entry("one"))
        #expect(try deep.read() == [entry("one")])
    }

    // MARK: What an entry may hold

    @Test func entriesKeepSpacesAndEscapedLineBreaks() throws {
        let texts = [
            "a line\nand another", "  spaces around  ", "\r\n", "\t", "\\n", "\"", "\u{2028}\u{85}",
            "é 写真 \u{1D11E}", "",
        ]
        let entries = try texts.map { try JSONEncoder().encode([$0]) }
        for entry in entries { try journal.append(entry) }
        #expect(try journal.read() == entries)
        #expect(try journal.read().map { try JSONDecoder().decode([String].self, from: $0)[0] } == texts)
        try journal.replace(with: entries.reversed())
        #expect(try journal.read() == entries.reversed())
    }

    @Test func emptyEntryIsAnEntry() throws {
        try journal.append(Data())
        try journal.append(entry("one"))
        try journal.append(Data())
        #expect(try journal.read() == [Data(), entry("one"), Data()])
    }

    @Test func veryLongEntriesComeBackWhole() throws {
        let long = entry(length: 5_000_000), longer = entry(length: 5_000_001)
        try journal.append(long)
        try journal.append(entry("short"))
        try journal.append(longer)
        #expect(try journal.read() == [long, entry("short"), longer])
    }

    @Test func manyEntriesKeepTheirOrder() throws {
        let entries = (0..<20_000).map { entry("entry \($0)") }
        try journal.replace(with: entries)
        for number in 0..<50 { try journal.append(entry("later \(number)")) }
        #expect(try journal.read() == entries + (0..<50).map { entry("later \($0)") })
    }

    // MARK: Torn entries

    /// A kill can cut an entry anywhere, also just before the line break that makes it whole.
    @Test func tornLastEntryOfAnyLengthIsLeftOut() throws {
        // About as long as a request for ten photos.
        let torn = entry(length: 700)
        for length in 0...torn.count {
            try write("one\ntwo\n", torn.prefix(length))
            #expect(try journal.read() == [entry("one"), entry("two")], "torn after \(length) bytes")
        }
    }

    /// The journal looks for the last whole entry in blocks of 4096 bytes, so the lengths around those matter.
    @Test(arguments: Array(0...12) + [4086, 4087, 4088, 4089, 4095, 4096, 4097, 8183, 8184, 8185, 8192, 8193, 9000])
    func nextEntryDoesNotJoinATornOne(length: Int) throws {
        try write("one\ntwo\n", entry(length: 9000).prefix(length))
        try journal.append(entry("three"))
        #expect(try Data(contentsOf: file) == Data("one\ntwo\nthree\n".utf8))
        #expect(try journal.read() == [entry("one"), entry("two"), entry("three")])
    }

    @Test(arguments: [1, 5, 4095, 4096, 4097, 9000])
    func tornFirstEntryLeavesAnEmptyLog(length: Int) throws {
        try write("", entry(length: 9000).prefix(length))
        #expect(try journal.read().isEmpty)
        try journal.append(entry("one"))
        #expect(try Data(contentsOf: file) == Data("one\n".utf8))
    }

    // MARK: Failures

    @Test func logThatCannotBeReadIsNotAnEmptyLog() throws {
        try journal.append(entry("one"))
        try setMode(0, of: file)
        #expect(throws: (any Error).self) { try journal.read() }
        try setMode(0o600, of: file)
        // The same when it is the folder that cannot be looked into.
        try setMode(0, of: folder.url)
        #expect(throws: (any Error).self) { try journal.read() }
        try setMode(0o700, of: folder.url)
        #expect(try journal.read() == [entry("one")])
    }

    @Test func appendThatCannotOpenTheFileLeavesItAsItWas() throws {
        try journal.append(entry("one"))
        try setMode(0o400, of: file)
        #expect(throws: (any Error).self) { try journal.append(entry("two")) }
        #expect(try journal.read() == [entry("one")])
    }

    @Test func replaceThatCannotTakeTheLogsPlaceLeavesTheOldLog() throws {
        try journal.append(entry("one"))
        // The new log can be written, and the old one cannot be replaced by it.
        #expect(chflags(file.path, UInt32(UF_IMMUTABLE)) == 0)
        #expect(throws: (any Error).self) { try journal.replace(with: [entry("two")]) }
        #expect(chflags(file.path, 0) == 0)
        #expect(try folder.contents() == ["test.journal": Data("one\n".utf8)])
        try journal.replace(with: [entry("two")])
        #expect(try folder.contents() == ["test.journal": Data("two\n".utf8)])
    }

    @Test func whatAKilledReplaceLeftBehindDoesNotReachTheNextOne() throws {
        try journal.append(entry("one"))
        try entry(length: 9000).write(to: file.appendingPathExtension("draft"))
        #expect(try journal.read() == [entry("one")])
        try journal.replace(with: [entry("two")])
        #expect(try folder.contents() == ["test.journal": Data("two\n".utf8)])
    }

    #if os(macOS)
    /// In a process of its own, because the limit that makes the writes fail holds for all of it.
    @Test func writeThatFailsHalfwayLeavesTheLogAsItWas() async {
        await #expect(processExitsWith: .success) {
            let folder = try TemporaryFolder()
            let journal = FileJournal(file: folder.url.appending(component: "test.journal"))
            try journal.append(Data("one".utf8))
            let before = try folder.contents()
            // Room for part of the entry, so the write starts well and then fails.
            limitFiles(to: 1000)
            let tooLong = Data(repeating: 65, count: 5000)
            #expect(throws: (any Error).self) { try journal.append(tooLong) }
            #expect(try folder.contents() == before)
            #expect(throws: (any Error).self) { try journal.replace(with: [tooLong]) }
            #expect(try folder.contents() == before)
            limitFiles(to: nil)
            try journal.append(Data("two".utf8))
            #expect(try journal.read() == [Data("one".utf8), Data("two".utf8)])
        }
    }

    /// It would come back as two entries, and neither would mean anything.
    @Test func entryWithALineBreakOfItsOwnIsRefused() async {
        await #expect(processExitsWith: .signal(SIGTRAP)) {
            try FileJournal(file: TemporaryFolder().url.appending(component: "test.journal")).append(Data("a\nb".utf8))
        }
    }
    #endif

    // MARK: Everything together

    /// Appends, torn entries, replaced logs and reads in any order, next to a plain array that does the same.
    @Test func logEqualsItsEntriesInAnyOrderOfEvents() throws {
        var random = SeededGenerator(seed: 7)
        var expected: [Data] = []
        for step in 0..<300 {
            func some() -> Data { entry(length: [0, 1, 40, 4095, 4096, 10_000].randomElement(using: &random)!) }
            switch Int.random(in: 0..<10, using: &random) {
            case 0..<5:
                let new = some()
                try journal.append(new)
                expected.append(new)
            case 5..<9:
                let torn = some()
                let handle = try FileHandle(forWritingTo: file, creating: true)
                try handle.seekToEnd()
                try handle.write(contentsOf: torn.prefix(Int.random(in: 0...torn.count, using: &random)))
                try handle.close()
            default:
                expected = Array(expected.suffix(Int.random(in: 0...3, using: &random)))
                try journal.replace(with: expected)
            }
            try #require(try FileJournal(file: file).read() == expected, "after step \(step)")
        }
    }

    // MARK: Helpers

    private func entry(_ text: String) -> Data { Data(text.utf8) }
    private func entry(length: Int) -> Data { Data((0..<length).map { UInt8(97 + $0 % 26) }) }
    private func write(_ whole: String, _ torn: Data) throws { try (Data(whole.utf8) + torn).write(to: file) }
    private func setMode(_ mode: Int, of url: URL) throws {
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
    }
}

extension FileHandle {
    fileprivate convenience init(forWritingTo file: URL, creating: Bool) throws {
        if creating, !FileManager.default.fileExists(atPath: file.path) { try Data().write(to: file) }
        try self.init(forWritingTo: file)
    }
}
