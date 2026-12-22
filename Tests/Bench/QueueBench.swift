import Foundation
import LookTwiceCore
import LookTwiceFake
import Synchronization

/// A delete queue on a fake library, with storage that outlives it.
public final class QueueBench: Sendable {
    public let library = FakeLibrary()
    public let store = MemoryStore()
    public let attempts = MemoryJournal()
    public let copyStorage = MemoryJournal()
    public let clock = TestClock()
    public let exporter: FakeExporter

    public init() { exporter = FakeExporter(library) }

    public func launch(gates: Gates = .open, rules: ContractRules = ContractRules()) async throws -> DeleteQueue {
        try await DeleteQueue(
            library: library, deleter: library, store: store, journal: attempts,
            copies: CopyJournal(copyStorage), gates: gates, rules: rules, now: { self.clock.now })
    }

    public func launchWithCopies(gates: Gates = .open, rules: ContractRules = ContractRules()) async throws
        -> (DeleteQueue, CopyMaker, CopyJournal)
    {
        let journal = try CopyJournal(copyStorage)
        let queue = try await DeleteQueue(
            library: library, deleter: library, store: store, journal: attempts, copies: journal, gates: gates,
            rules: rules, now: { self.clock.now })
        let maker = CopyMaker(
            library: library, saver: library, exporter: exporter, files: library, journal: journal, queue: queue,
            gates: gates, workspace: FileManager.default.temporaryDirectory.appending(component: UUID().uuidString),
            rules: rules, now: { self.clock.now })
        return (queue, maker, journal)
    }
}

/// A clock that moves one second with every reading, so no two events share a time.
public final class TestClock: Sendable {
    private let time = Mutex(Date(timeIntervalSinceReferenceDate: 800_000_000))
    public init() {}
    public var now: Date {
        time.withLock {
            $0 += 1
            return $0
        }
    }
    public func advance(by interval: TimeInterval) { time.withLock { $0 += interval } }
}

extension Gates {
    /// Everything on, with thresholds that only mean something to the fake analyzer.
    public static var open: Gates {
        var gates = Gates()
        gates.realDeletes = true
        gates.levels = [.strict: 0.1, .standard: 0.2, .relaxed: 0.3]
        gates.faceBandWidth = 0.1
        gates.onlyHere = true
        gates.utilityList = true
        gates.rawQueueing = true
        gates.burstQueueing = true
        gates.copyJobs = true
        return gates
    }
}

extension Set<Protection> {
    /// The user was shown whatever protects the item, and overrides it.
    public static var all: Self { Set(Protection.allCases) }
}

extension LibraryItem {
    /// A photo taken some seconds into the test day.
    public static func photo(_ id: ItemID, at seconds: Double = 0, name: String? = nil, favorite: Bool = false)
        -> LibraryItem
    {
        LibraryItem(
            id: id, capturedAt: Date(timeIntervalSinceReferenceDate: 750_000_000 + seconds), pixelWidth: 4032,
            pixelHeight: 3024, isFavorite: favorite,
            files: [LibraryFile(role: .photo, name: name ?? "\(id.rawValue).HEIC", type: "public.heic")])
    }

    public static func video(_ id: ItemID, at seconds: Double = 0, name: String? = nil) -> LibraryItem {
        LibraryItem(
            id: id, media: .video, capturedAt: Date(timeIntervalSinceReferenceDate: 750_000_000 + seconds),
            pixelWidth: 3840, pixelHeight: 2160, duration: 10,
            files: [LibraryFile(role: .video, name: name ?? "\(id.rawValue).MOV", type: "com.apple.quicktime-movie")])
    }
}

extension PhotoGroup {
    /// A look-alike group whose ranking is the order given.
    public static func of(_ members: ItemID..., level: GroupingLevel = .standard) -> PhotoGroup {
        of(members, level: level)
    }
    public static func of(_ members: [ItemID], level: GroupingLevel = .standard) -> PhotoGroup {
        PhotoGroup(
            kind: .lookAlike(level), members: members.sorted(), ranking: members,
            lostOn: Dictionary(uniqueKeysWithValues: members.dropFirst().map { ($0, .aesthetics) }), revision: 2,
            threshold: 0.2)
    }
}
