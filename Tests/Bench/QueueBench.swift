import Foundation
import LookTwiceCore
import LookTwiceFake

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
        try await launchWithCopies(gates: gates, rules: rules).0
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

    public static func live(_ id: ItemID) -> LibraryItem {
        var item = photo(id)
        item.traits = [.live, .hdr, .depth]
        item.files.append(LibraryFile(role: .pairedVideo, name: "\(id).MOV", type: "com.apple.quicktime-movie"))
        return item
    }

    public static func raw(_ id: ItemID, at seconds: Double = 0) -> LibraryItem {
        var item = photo(id, at: seconds)
        item.files.append(
            LibraryFile(role: .alternatePhoto, name: "\(id).DNG", type: "com.adobe.raw-image", isRAW: true))
        return item
    }
}

extension Data {
    /// A file long enough for a smaller copy to save something.
    public static let file = Data(repeating: 7, count: 1000)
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

extension ReviewOpening {
    public var list: Snapshot? { if case .opened(let list, _) = self { list } else { nil } }
    public var held: [ItemID: HoldReason] {
        switch self {
        case .opened(_, let held), .refused(_, let held): held
        }
    }
    public var refusal: ReviewRefusal? { if case .refused(let refusal, _) = self { refusal } else { nil } }
}

extension Confirmation {
    public var summary: AttemptSummary? { if case .answered(let summary, _) = self { summary } else { nil } }
    public var refusal: SendRefusal? { if case .notSent(let refusal) = self { refusal } else { nil } }
}
