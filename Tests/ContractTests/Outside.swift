import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Synchronization

/// Everything an engine can reach, with each call counted, so a test can make something happen just before any
/// one of them: an edit in Photos, a write that fails, a cut in access, or the app being killed.
///
/// A killed app changes nothing from then on. Its code is left to run to the end, and all it tries fails.
final class Outside: Sendable {
    /// The call to come before: the one with this number, or the next one with this name.
    enum Call: Equatable { case number(Int), named(String) }

    private struct State {
        var calls: [String] = []
        var events: [(call: Call, happen: @Sendable (String) -> Void)] = []
        /// What the app does about an event.
        var follow: (@Sendable () async -> Void)?
        var isDead = false
        var interrupted: String?
        /// The library when the count began, and right before and after the first event.
        var start: [ItemID: Picture] = [:]
        var around: (before: [ItemID: Picture], after: [ItemID: Picture])?
        var saved: [ItemID] = []
        var isJournaledFirst = true
    }

    /// What a user sees of an item.
    struct Picture: Equatable {
        let item: LibraryItem
        let content: Data
        let placement: Placement
        let isHidden: Bool
    }

    let bench: EngineBench
    private let state = Mutex(State())

    init(_ bench: EngineBench) { self.bench = bench }

    func launch(rules: ContractRules = ContractRules(), conditions: any WorkConditions = AlwaysAllowed()) async throws
        -> ReviewEngine
    {
        var parts = bench.parts(rules: rules)
        parts.conditions = conditions
        parts.library = self
        parts.deleter = self
        parts.saver = self
        parts.exporter = self
        parts.files = self
        parts.store = self
        parts.attemptJournal = Journal(outside: self, storage: bench.attempts)
        parts.copyJournal = Journal(outside: self, storage: bench.copyStorage)
        return try await bench.launch(parts)
    }

    // MARK: Events

    /// Counts calls from here on.
    func startCounting() {
        let start = pictures
        state.withLock {
            $0 = State()
            $0.start = start
        }
    }

    /// Makes something happen just before a call.
    /// - Parameter follow: what the app does about it, as soon as its running call can wait for that.
    func before(
        _ call: Call, _ happen: @escaping @Sendable () -> Void, then follow: (@Sendable () async -> Void)? = nil
    ) {
        let event: @Sendable (String) -> Void = { [self] call in
            let before = pictures
            happen()
            let after = pictures
            state.withLock {
                guard $0.around == nil else { return }
                $0.around = (before, after)
                $0.interrupted = call
                $0.follow = follow
            }
        }
        state.withLock { $0.events.append((call, event)) }
    }

    func kill() { state.withLock { $0.isDead = true } }

    var calls: [String] { state.withLock(\.calls) }
    /// The call the first event came before. nil when none came to that.
    var interrupted: String? { state.withLock(\.interrupted) }

    /// The number of the last call that read items before a journal was written to.
    var lastLook: Int {
        state.withLock { state in
            let write = state.calls.firstIndex(of: "append") ?? state.calls.count
            return state.calls[..<write].lastIndex(of: "items") ?? 0
        }
    }

    /// Every item a save request has put into the library.
    var saved: [ItemID] { state.withLock(\.saved) }
    /// Each of them had its identifier in the copy journal before it was there.
    var isJournaledFirst: Bool { state.withLock(\.isJournaledFirst) }

    /// Whether every item is still as it was when the count began, but for what the event did to it.
    var leftEveryItemAlone: Bool {
        let now = pictures
        return state.withLock { state in
            func holds(_ earlier: [ItemID: Picture], _ later: [ItemID: Picture]) -> Bool {
                earlier.allSatisfy { later[$0.key] == $0.value }
            }
            guard let around = state.around else { return holds(state.start, now) }
            return holds(state.start, around.before) && holds(around.after, now)
        }
    }

    private var pictures: [ItemID: Picture] {
        bench.library.entries.mapValues {
            Picture(item: $0.item, content: $0.content, placement: $0.placement, isHidden: $0.isHidden)
        }
    }

    // MARK: Counting

    private func count(_ call: String) {
        let happen = state.withLock { state in
            let number = state.calls.count
            state.calls.append(call)
            let due = state.events.firstIndex { $0.call == .number(number) || $0.call == .named(call) }
            return due.map { state.events.remove(at: $0).happen }
        }
        happen?(call)
    }

    /// A call that waits for its answer gives the app time to hear of the event.
    private func wait(_ call: String) async {
        count(call)
        let follow = state.withLock { state in
            defer { state.follow = nil }
            return state.follow
        }
        await follow?()
    }

    private struct Killed: Error {}
    private var isDead: Bool { state.withLock(\.isDead) }

    private func change(_ call: String) throws {
        count(call)
        if isDead { throw Killed() }
    }

    fileprivate struct Journal: JournalStorage {
        let outside: Outside
        let storage: MemoryJournal

        func read() throws -> [Data] { try storage.read() }
        func append(_ entry: Data) throws {
            try outside.change("append")
            try storage.append(entry)
        }
        func replace(with entries: [Data]) throws {
            try outside.change("replace")
            try storage.replace(with: entries)
        }
    }
}

// MARK: - Photos

extension Outside: PhotoLibrary, PhotoDeleter {
    func access() -> PhotosAccess {
        count("access")
        return bench.library.access()
    }
    func identifiers() -> [ItemID] {
        count("identifiers")
        return bench.library.identifiers()
    }
    func items(_ ids: Set<ItemID>) -> [ItemID: LibraryItem] {
        count("items")
        return bench.library.items(ids)
    }
    func items(capturedNear dates: Set<Date>) -> [LibraryItem] {
        count("items captured near")
        return bench.library.items(capturedNear: dates)
    }
    func historyToken() -> HistoryToken? { bench.library.historyToken() }
    func history(since token: HistoryToken) throws(HistoryUnavailable) -> Set<ItemID> {
        try bench.library.history(since: token)
    }
    func notices() -> AsyncStream<LibraryNotice> { bench.library.notices() }

    func delete(_ items: [ItemID]) async -> DeleteAnswer {
        await wait("delete")
        if isDead { return .refused }
        let answer = await bench.library.delete(items)
        await wait("answer")
        return answer
    }
}

// MARK: - Copies

extension Outside: CopySaver, CopyExporter, ItemFiles {
    func save(_ copy: CopyToSave, willSave: @escaping @Sendable (ItemID) throws -> Void) async -> SaveAnswer {
        await wait("save")
        if isDead { return .failed("Killed.") }
        // iOS shows no albums below full access, so a copy saved then joins none. The fake would add it.
        if bench.library.access() != .full {
            bench.library.onSave(SaveBehavior(alter: { $0.placement.albums = [] }))
        }
        let answer = await bench.library.save(copy) { [self] id in
            try willSave(id)
            try change("commit")
            let isJournaled = bench.copyStorage.names(id)
            state.withLock {
                $0.saved.append(id)
                $0.isJournaledFirst = $0.isJournaledFirst && isJournaled
            }
        }
        await wait("saved")
        return answer
    }
    func placements(of items: Set<ItemID>) -> [ItemID: Placement] {
        count("placements")
        return bench.library.placements(of: items)
    }

    func facts(of item: ItemID) async throws(ItemFileError) -> MediaFacts {
        await wait("facts of an item")
        return try await bench.exporter.facts(of: item)
    }
    func write(
        _ kind: CopyKind, of original: ItemID, to file: URL,
        progress: @escaping @Sendable (CopyProgress.Step) -> Void
    ) async throws {
        await wait("write")
        if isDead { throw Killed() }
        try await bench.exporter.write(kind, of: original, to: file, progress: progress)
        await wait("written")
    }
    func facts(ofFile file: URL) async throws -> MediaFacts {
        await wait("facts of the file")
        return try await bench.exporter.facts(ofFile: file)
    }
    func digest(ofFile file: URL) async throws -> FileDigest {
        await wait("digest of the file")
        return try await bench.exporter.digest(ofFile: file)
    }

    func digest(of item: ItemID) async throws(ItemFileError) -> FileDigest {
        await wait("digest")
        let digest = try await bench.library.digest(of: item)
        await wait("digest read")
        return digest
    }
    func stillDigest(of livePhoto: ItemID) async throws(ItemFileError) -> FileDigest {
        await wait("digest of the still")
        return try await bench.library.stillDigest(of: livePhoto)
    }
    func measuredLength(of item: ItemID) async throws(ItemFileError) -> Int64 {
        await wait("measured length")
        return try await bench.library.measuredLength(of: item)
    }
    func trackLength(of video: ItemID) async throws(ItemFileError) -> Int64? {
        await wait("track length")
        return try await bench.library.trackLength(of: video)
    }
}

// MARK: - The store

extension Outside: Store {
    func rows() throws -> [AssetRow] { try bench.store.rows() }
    func save(rows: [AssetRow]) throws {
        try change("save rows")
        try bench.store.save(rows: rows)
    }
    func remove(rows: Set<ItemID>) throws {
        try change("remove rows")
        try bench.store.remove(rows: rows)
    }

    func distances() throws -> [PairDistance] { try bench.store.distances() }
    func save(distances: [PairDistance]) throws {
        try change("save distances")
        try bench.store.save(distances: distances)
    }
    func remove(distances: Set<ItemPair>) throws {
        try change("remove distances")
        try bench.store.remove(distances: distances)
    }

    func groups() throws -> [PhotoGroup] { try bench.store.groups() }
    func save(groups: [PhotoGroup]) throws {
        try change("save groups")
        try bench.store.save(groups: groups)
    }
    func remove(groups: Set<PhotoGroup.ID>) throws {
        try change("remove groups")
        try bench.store.remove(groups: groups)
    }

    func decisions() throws -> [Decision] { try bench.store.decisions() }
    func save(decisions: [Decision]) throws {
        try change("save decisions")
        try bench.store.save(decisions: decisions)
    }
    func remove(decisions: Set<ItemID>) throws {
        try change("remove decisions")
        try bench.store.remove(decisions: decisions)
    }

    func appState() throws -> AppState? { try bench.store.appState() }
    func save(appState: AppState) throws {
        try change("save app state")
        try bench.store.save(appState: appState)
    }

    func erase() throws {
        try change("erase")
        try bench.store.erase()
    }
}
