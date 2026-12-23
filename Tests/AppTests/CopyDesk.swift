import Foundation
import LookTwiceFake
import Synchronization
import Testing

@testable import LookTwice
@testable import LookTwiceCore

/// The app on a library in memory in which it may make smaller copies. In CI the gate for those is closed.
final class CopyDesk {
    let library = FakeLibrary()
    let files: HeldFiles
    let model: AppModel
    var navigator: Navigator { model.navigator }
    var session: Session { model.library! }
    var runner: CopyRunner { session.copyRunner }

    convenience init(_ items: LibraryItem...) async throws { try await self.init(items) }

    init(_ items: [LibraryItem]) async throws {
        files = HeldFiles(library)
        for item in items { library.add(item, content: Data(repeating: 7, count: 1000)) }
        var gates = Gates.allClosed
        gates.copyJobs = true
        let parts = ReviewEngine.Parts(
            library: library, deleter: library, saver: files, exporter: files, files: files, analyzer: FakeAnalyzer(),
            store: MemoryStore(), attemptJournal: MemoryJournal(), copyJournal: MemoryJournal(), gates: gates,
            workspace: .temporaryDirectory.appending(component: UUID().uuidString))
        let session = Session(
            engine: try await ReviewEngine(parts), media: SampleMedia(library: library, manifest: try .load()))
        model = AppModel(own: OwnLibrary { session } askForAccess: {} chooseMore: {}, container: nil)
        // As if the user had closed the welcome, and nothing is stored of that.
        model.showsWelcome = false
        UserDefaults.standard.removeObject(forKey: "hasSeenWelcome")
        await model.start()
        await session.engine.finishWork()
        try await until { session.hasWholeLibrary }
    }

    func row(_ item: ItemID) -> AssetRow { session.index.rows[item]! }

    /// Makes a copy that passes its checks.
    func copy(_ item: ItemID, as kind: CopyKind = .video1080) async throws -> ItemID {
        let copy = try await session.engine.copies.make(kind, of: item).copy!
        try await until { session.overview.copies.contains { $0.copy == copy && $0.isReplacement } }
        return copy
    }

    /// Adds a copy that is known only from its file name, as after the app was installed anew.
    @discardableResult func uncheckedCopy(of item: ItemID) async throws -> CopyListEntry {
        var copy = LibraryItem.video(ItemID("copy-of-\(item)"), isLarge: false)
        copy.files[0].name = CopyName.make(for: library[item]!.item)
        library.add(copy, content: Data(repeating: 7, count: 400))
        var entry: CopyListEntry?
        try await until {
            entry = session.overview.copies.first { $0.copy == copy.id && $0.offersCheckAgain }
            return entry != nil
        }
        return entry!
    }

    /// Has a copy under way that is never done.
    func startCopy(of item: ItemID, _ kind: CopyKind = .video1080) async throws {
        files.exporter.onWrite { $0.pace = .seconds(10_000) }
        ask(for: item, kind)
        try await until { !session.locks(on: row(item)).isEmpty }
    }

    /// As the button of the sheet does it.
    func ask(for item: ItemID, _ kind: CopyKind = .video1080) {
        runner.add([CopyRunner.Job(item: item, kind: kind, isOverriding: false)], in: session)
    }

    /// Waits for what happens by itself.
    func until(_ location: SourceLocation = #_sourceLocation, _ isSo: () throws -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(60)
        while try !isSo() {
            try #require(ContinuousClock.now < end, "This did not come in time.", sourceLocation: location)
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}

extension LibraryItem {
    /// A video of which a copy at 1080p is offered, unless it is no larger than that itself.
    nonisolated static func video(_ id: ItemID, isLarge: Bool = true, bytes: Int64? = 1000) -> LibraryItem {
        LibraryItem(
            id: id, media: .video, capturedAt: Date(timeIntervalSinceReferenceDate: 800_000_000),
            pixelWidth: isLarge ? 3840 : 1920, pixelHeight: isLarge ? 2160 : 1080, duration: 10,
            files: [
                LibraryFile(role: .video, name: "\(id).MOV", type: "com.apple.quicktime-movie", byteCount: bytes)
            ])
    }
}

/// Reads and writes as the fakes do. A test can hold up one kind of work until it lets it go.
nonisolated final class HeldFiles: CopyExporter, CopySaver, ItemFiles {
    enum Work { case look, save, check, measure }

    let exporter: FakeExporter
    private let library: FakeLibrary
    private let state = Mutex((done: [Work: [ItemID]](), allowed: [Work: Int]()))

    init(_ library: FakeLibrary) {
        self.library = library
        exporter = FakeExporter(library)
    }

    /// The items of this kind of work so far, one after the other.
    func items(_ work: Work) -> [ItemID] { state.withLock { $0.done[work] ?? [] } }

    /// - Parameter count: how much of this work still goes through.
    func hold(_ work: Work, after count: Int = 0) { state.withLock { $0.allowed[work] = count } }
    func letGo(_ work: Work) { state.withLock { $0.allowed[work] = nil } }

    private func begin(_ work: Work, _ item: ItemID) async {
        let number = state.withLock {
            $0.done[work, default: []].append(item)
            return $0.done[work]!.count
        }
        while state.withLock({ number > $0.allowed[work] ?? .max }) {
            // In a task of its own: a read or a save can't be called off, and this one can't either.
            await Task { try? await Task.sleep(for: .milliseconds(2)) }.value
        }
    }

    // MARK: The files

    func facts(of item: ItemID) async throws(ItemFileError) -> MediaFacts {
        await begin(.look, item)
        return try await exporter.facts(of: item)
    }

    func write(
        _ kind: CopyKind, of original: ItemID, to file: URL,
        progress: @escaping @Sendable (CopyProgress.Step) -> Void
    ) async throws { try await exporter.write(kind, of: original, to: file, progress: progress) }

    func facts(ofFile file: URL) async throws -> MediaFacts { try await exporter.facts(ofFile: file) }
    func digest(ofFile file: URL) async throws -> FileDigest { try await exporter.digest(ofFile: file) }

    func save(_ copy: CopyToSave, willSave: @escaping @Sendable (ItemID) throws -> Void) async -> SaveAnswer {
        await begin(.save, copy.original)
        return await library.save(copy, willSave: willSave)
    }

    func placements(of items: Set<ItemID>) -> [ItemID: Placement] { library.placements(of: items) }

    func digest(of item: ItemID) async throws(ItemFileError) -> FileDigest {
        await begin(.check, item)
        return try await library.digest(of: item)
    }

    func stillDigest(of livePhoto: ItemID) async throws(ItemFileError) -> FileDigest {
        try await library.stillDigest(of: livePhoto)
    }

    func measuredLength(of item: ItemID) async throws(ItemFileError) -> Int64 {
        await begin(.measure, item)
        return try await library.measuredLength(of: item)
    }

    func trackLength(of video: ItemID) async throws(ItemFileError) -> Int64? {
        try await library.trackLength(of: video)
    }
}
