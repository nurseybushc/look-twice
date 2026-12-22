import Foundation
import LookTwiceCore
import LookTwiceFake
import Synchronization

/// Everything but the app: the photo library, the disk and the clock. It outlives every launch, as it does on a
/// device.
public final class World: Sendable {
    public let library: FakeLibrary
    // What the app keeps on disk.
    public let store = MemoryStore()
    public let attempts = MemoryJournal()
    public let copies = MemoryJournal()

    public let analyzer = FakeAnalyzer()
    let clock = Clock()
    private let exporter: FakeExporter
    private let trouble = Mutex(Trouble.none)
    private let strangers = Mutex(0)
    private let workspace = FileManager.default.temporaryDirectory.appending(component: "driver-\(UUID().uuidString)")

    init(_ scenario: Scenario) {
        library = FakeLibrary(access: scenario.access)
        exporter = FakeExporter(library)
        scenario.items.forEach(add)
        library.holdNotices()
    }

    /// What an engine runs on. It is the fakes themselves, except that a copy job passes through here.
    func parts(for scenario: Scenario, off: Set<ContractRule>) -> ReviewEngine.Parts {
        var parts = ReviewEngine.Parts(
            library: library, deleter: library, saver: self, exporter: self, files: library, analyzer: analyzer,
            store: store, attemptJournal: attempts, copyJournal: copies, gates: scenario.gates, workspace: workspace)
        parts.now = { [clock] in clock.now }
        parts.rules = ContractRules(switchedOff: off)
        return parts
    }

    // MARK: The library

    func add(_ item: Item) {
        // Without a look of its own a photo is a million away from the next one.
        let look = item.look ?? strangers.withLock { count in
            count += 1
            return Double(count) * -1_000_000
        }
        analyzer.set(look: look, for: item.id)
        analyzer.set(item.scores, for: item.id)
        library.add(item.inLibrary, content: Self.content(ofFile: item.name, isVideo: item.kind == .video))
        if item.isHidden { library.setHidden(true, item.id) }
        if !item.isSelected { library.setSelected(false, item.id) }
    }

    /// The bytes of a file go by its name. A copy the script made up holds what a copy of the item it names would hold,
    /// so Check again can find that it passes.
    private static func content(ofFile name: String, isVideo: Bool) -> Data {
        guard let copy = CopyName(name) else {
            return Data(name.utf8) + Data(count: max(0, 1000 - name.utf8.count))
        }
        let original = content(ofFile: copy.original, isVideo: isVideo)
        return isVideo ? original.prefix(original.count * 2 / 5) : original
    }

    /// Puts another file in the place of an item's own. No two such files are the same.
    func rewrite(_ id: ItemID) {
        guard var content = library[id]?.content else { return }
        content[content.startIndex] &+= 1
        library.replaceContent(content, of: id)
    }

    func replaceIdentifiers() {
        // What is known of "a'" moves on to "a''" before that of "a" takes its place.
        for (old, new) in library.replaceIdentifiers().sorted(by: { $0.key > $1.key }) {
            analyzer.set(new, like: old)
            exporter.set(new, like: old)
        }
    }

    // MARK: The disk

    /// Makes every write fail, which is what keeps an app that was killed from changing anything.
    func cutOffDisk(_ isCutOff: Bool = true) {
        store.fail(isCutOff)
        attempts.fail(isCutOff)
        copies.fail(isCutOff)
    }

    func removeTemporaryFiles() { try? FileManager.default.removeItem(at: workspace) }
}

// MARK: - Copy jobs

/// What happens to a copy job on its way.
enum Trouble: Sendable {
    /// The moment at which the app is killed.
    enum Moment: String, CaseIterable { case export, request, commit, saved }

    case none
    /// It stands still while the file is being written. false when it is not to go on.
    case pause(Pause<Bool>)
    case kill(Moment)
    /// The copy journal cannot be written to inside the save request.
    case fullDisk
    /// The new item comes without its favorite mark, or without its date if it has no such mark.
    case loss
}

private struct Killed: Error {}

extension World: CopySaver, CopyExporter {
    func meet(_ trouble: Trouble) { self.trouble.withLock { $0 = trouble } }

    public func write(
        _ kind: CopyKind, of original: ItemID, to file: URL,
        progress: @escaping @Sendable (CopyProgress.Step) -> Void
    ) async throws {
        switch trouble.withLock({ $0 }) {
        case .pause(let pause):
            guard await pause.wait() == true else { throw Killed() }
        case .kill(.export):
            try Data("half".utf8).write(to: file)
            cutOffDisk()
            throw Killed()
        default: break
        }
        try await exporter.write(kind, of: original, to: file, progress: progress)
    }

    public func save(_ copy: CopyToSave, willSave: @escaping @Sendable (ItemID) throws -> Void) async -> SaveAnswer {
        let trouble = trouble.withLock { $0 }
        var behavior = SaveBehavior()
        switch trouble {
        case .kill(.request):
            cutOffDisk()
            return .failed("Killed.")
        case .loss:
            behavior.alter = { if $0.item.isFavorite { $0.item.isFavorite = false } else { $0.item.capturedAt = nil } }
        default: break
        }
        library.onSave(behavior)
        let facts = try? await exporter.facts(ofFile: copy.file)
        let answer = await library.save(copy) { [self] id in
            if case .fullDisk = trouble { copies.fail() }
            defer { if case .fullDisk = trouble { copies.fail(false) } }
            try willSave(id)
            if case .kill(.commit) = trouble {
                cutOffDisk()
                throw Killed()
            }
            // The new item looks like the one it was made from, and its file is the one just written.
            analyzer.set(id, like: copy.original)
            if let facts { exporter.set(facts, for: id) }
        }
        if case .kill(.saved) = trouble { cutOffDisk() }
        return answer
    }

    public func placements(of items: Set<ItemID>) -> [ItemID: Placement] { library.placements(of: items) }
    public func facts(of item: ItemID) async throws(ItemFileError) -> MediaFacts {
        try await exporter.facts(of: item)
    }
    public func facts(ofFile file: URL) async throws -> MediaFacts { try await exporter.facts(ofFile: file) }
    public func digest(ofFile file: URL) async throws -> FileDigest { try await exporter.digest(ofFile: file) }
}

// MARK: - Waiting

/// A place where the app stands still until the script lets it go on: under the iOS prompt, and in an export.
final class Pause<Answer: Sendable>: Sendable {
    private let arrivals = AsyncStream.makeStream(of: Void.self)
    private let answers = AsyncStream.makeStream(of: Answer.self)

    /// Waits for the answer. nil when the task was cancelled before one came.
    func wait() async -> Answer? {
        arrivals.continuation.yield()
        return await answers.stream.first { _ in true }
    }

    func goOn(_ answer: Answer) { answers.continuation.yield(answer) }

    /// Starts some work, and returns as soon as it stands still here or has ended without coming this far.
    func start<Value: Sendable>(
        _ work: @escaping @Sendable () async throws -> Value
    ) async -> (task: Task<Value, any Error>, isWaiting: Bool) {
        let task = Task {
            defer { arrivals.continuation.finish() }
            return try await work()
        }
        return (task, await arrivals.stream.first { _ in true } != nil)
    }
}

/// A clock that moves a second with every reading, so no two things happen at the same time.
final class Clock: Sendable {
    private let time = Mutex(Date(timeIntervalSinceReferenceDate: 800_000_000))

    var now: Date {
        time.withLock {
            $0 += 1
            return $0
        }
    }
    func advance(byDays days: Double) { time.withLock { $0 += days * 24 * 60 * 60 } }
}
