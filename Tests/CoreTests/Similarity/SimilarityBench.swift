import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Synchronization
import Testing

/// A similarity engine whose reports are taken over the way the index and the delete queue do it.
///
/// Every list it reports is checked: no photo is in two groups, and a group that is there before and after a
/// pass is in every list in between.
actor SimilarityBench {
    nonisolated let analyzer: WatchedAnalyzer
    nonisolated let store = MemoryStore()
    private let gates: Gates
    private let rules: ContractRules
    private let conditions: any WorkConditions
    private var engine: SimilarityEngine

    private(set) var rows: [ItemID: AssetRow] = [:]
    private(set) var groups: [PhotoGroup] = []
    private(set) var lists: [[PhotoGroup]] = []
    private(set) var reports = 0
    private var edits = 0
    var pairs = CopyPairs()
    var level: GroupingLevel? = .standard

    init(
        gates: Gates = .levelsOnly, rules: ContractRules = ContractRules(), revision: Int = 2,
        conditions: any WorkConditions = AlwaysAllowed()
    ) {
        analyzer = WatchedAnalyzer(revision: revision)
        self.gates = gates
        self.rules = rules
        self.conditions = conditions
        engine = SimilarityEngine(analyzer: analyzer, store: store, gates: gates, conditions: conditions, rules: rules)
    }

    // MARK: The library

    /// Adds a photo, or gives it new content, which Photos marks with a new date.
    func put(_ item: LibraryItem) {
        edits += 1
        var item = item
        item.contentChangedAt = Date(timeIntervalSinceReferenceDate: Double(edits))
        item.modifiedAt = item.contentChangedAt
        rows[item.id] = AssetRow(item, size: .none)
    }
    func put(_ item: LibraryItem, look: Double) {
        analyzer.set(look: look, for: item.id)
        put(item)
    }
    func remove(_ item: ItemID) { rows[item] = nil }

    /// Changes something that leaves the content as it was, such as a date.
    func change(_ item: ItemID, _ change: (inout AssetRow) -> Void) { change(&rows[item]!) }

    func set(_ pairs: CopyPairs) { self.pairs = pairs }
    func set(_ level: GroupingLevel?) { self.level = level }

    // MARK: Passes

    /// Starts from the store again. Nothing in memory is left.
    func relaunch(as other: ImageAnalyzer? = nil, gates: Gates? = nil) {
        engine = SimilarityEngine(
            analyzer: other ?? analyzer, store: store, gates: gates ?? self.gates, conditions: conditions, rules: rules)
    }

    func pass() async {
        let before = groups
        lists = []
        let input = SimilarityEngine.Input(rows: rows, pairs: pairs, level: level, groups: groups)
        await engine.update(input) { await self.take($0) }
        for list in lists {
            let members = list.flatMap(\.members)
            #expect(Set(members).count == members.count, "a photo is in two groups")
            guard !Task.isCancelled else { continue }
            for group in list where !group.isBurst && !before.contains(group) {
                #expect(holds(group.members), "a group with two photos that do not match was listed for a while")
            }
            for group in groups {
                guard let earlier = before.first(where: { $0.id == group.id }) else { continue }
                // At another level a group stays only if its distances are known, which those of new content are not.
                if earlier.kind != group.kind, group.members.contains(where: { input.rows[$0]?.analysis != .analyzed }) {
                    continue
                }
                #expect(list.contains { $0.id == group.id }, "a group that stays was missing for a while")
            }
        }
    }

    /// Starts a pass and cancels it at this request.
    /// - Parameter holds: whether a request still waits for its answer, by its number and by how many were made.
    nonisolated func pass(
        cutAt cut: Int, holds: @escaping @Sendable (_ number: Int, _ made: Int) -> Bool = { _, _ in false }
    ) async {
        let pass = Mutex<Task<Void, Never>?>(nil)
        analyzer.onRequest { [analyzer] number in
            if number == cut {
                while pass.withLock({ $0 }) == nil { await Task.yield() }
                pass.withLock { $0?.cancel() }
            }
            while holds(number, analyzer.requests), !Task.isCancelled { await Task.yield() }
        }
        let task = Task { await self.pass() }
        pass.withLock { $0 = task }
        await task.value
        analyzer.onRequest(nil)
    }

    func forget() async { await engine.forget() }
    func forget(except items: Set<ItemID>) async { await engine.forget(except: items) }

    private func take(_ update: AnalysisUpdate) {
        guard !Task.isCancelled else { return }
        #expect(!update.findings.isEmpty || update.groups != nil, "a report with nothing in it")
        reports += 1
        for (item, finding) in update.findings {
            if let analysis = finding.analysis { rows[item]?.analysis = analysis }
            if let isUtility = finding.isUtility { rows[item]?.isUtility = isUtility }
            if let faceCount = finding.faceCount { rows[item]?.faceCount = faceCount }
        }
        guard let new = update.groups else { return }
        lists.append(new)
        groups = new
        #expect(update.groups?.allSatisfy { !$0.keeperWasChosen && !$0.isReviewed } == true)
    }

    // MARK: What must come out

    var members: [[ItemID]] { groups.map(\.members).sorted { $0[0] < $1[0] } }

    /// Every photo that can be compared, in order.
    private var sequence: [AssetRow] {
        let keepsPairsApart = !rules.switchedOff.contains(.pairNeverBothQueued)
        return rows.values.filter { row in
            row.media == .photo && row.burst == nil && row.capturedAt != nil && !row.state.isRAW
                && !row.traits.contains(.screenshot) && analyzer.skips[row.id] == nil
                && !(keepsPairsApart && pairs.originals(of: row.id).contains { rows[$0] != nil })
        }.sorted { ($0.capturedAt!, $0.id) < ($1.capturedAt!, $1.id) }
    }

    /// Whether the later of two photos is within ten photos and a minute of the earlier one, and looks alike.
    private func match(_ new: Int, _ old: Int, in photos: [AssetRow], under threshold: Double) -> Bool {
        new - old <= 10 && photos[new].capturedAt!.timeIntervalSince(photos[old].capturedAt!) <= 60
            && abs(analyzer.looks[photos[new].id]! - analyzer.looks[photos[old].id]!) < threshold
    }

    /// Whether every two of these photos match, which is what a group promises.
    private func holds(_ members: [ItemID]) -> Bool {
        guard let level, let threshold = gates.levels[level] else { return false }
        let photos = sequence
        let places = photos.indices.filter { members.contains(photos[$0].id) }
        return places.count == members.count
            && places.allSatisfy { new in places.allSatisfy { $0 >= new || match(new, $0, in: photos, under: threshold) } }
    }

    /// The groups worked out from the definition alone, with every distance taken from the fake.
    func groupsByDefinition() -> Set<[ItemID]> {
        let photos = sequence
        var groups: [[Int]] = []
        if let level, let threshold = gates.levels[level] {
            for new in photos.indices {
                let home = groups.lastIndex { $0.allSatisfy { match(new, $0, in: photos, under: threshold) } }
                if let home { groups[home].append(new) } else { groups.append([new]) }
            }
        }
        var expected = Set(groups.filter { $0.count > 1 }.map { $0.map { photos[$0].id } })
        for burst in Dictionary(grouping: rows.values.filter { $0.burst != nil }, by: \.burst).values where burst.count > 1 {
            expected.insert(burst.sorted { ($0.capturedAt!, $0.id) < ($1.capturedAt!, $1.id) }.map(\.id))
        }
        return expected
    }

    /// Checks everything a finished pass has to leave behind.
    func check(_ note: Comment? = nil, sourceLocation: SourceLocation = #_sourceLocation) throws {
        #expect(Set(groups.map(\.members)) == groupsByDefinition(), note, sourceLocation: sourceLocation)
        for row in rows.values {
            let skip = analyzer.skips[row.id]
            let isCopy = pairs.originals(of: row.id).contains { rows[$0] != nil }
            let expected: AssetRow.Analysis =
                row.media == .video
                ? .notNeeded
                : row.burst != nil || row.state.isRAW || row.traits.contains(.screenshot)
                    ? .skipped(.excludedType)
                    : isCopy ? .skipped(.copyOfItemInView) : skip.map { .skipped($0) } ?? .analyzed
            #expect(row.analysis == expected, "\(row.id)", sourceLocation: sourceLocation)
        }
        // Exactly the pairs within the limits are stored, and nothing about a photo out of view.
        let sequence = rows.values.filter { $0.analysis == .analyzed }
            .sorted { ($0.capturedAt!, $0.id) < ($1.capturedAt!, $1.id) }
        var needed: Set<ItemPair> = []
        for new in sequence.indices {
            for old in sequence.indices where old < new && new - old <= 10 {
                if sequence[new].capturedAt!.timeIntervalSince(sequence[old].capturedAt!) <= 60 {
                    needed.insert(ItemPair(sequence[old].id, sequence[new].id))
                }
            }
        }
        #expect(Set(try store.distances().map(\.pair)) == needed, note, sourceLocation: sourceLocation)
    }
}

/// Passes requests on to the fake, counts how many run at once, and lets a test act before each one.
final class WatchedAnalyzer: ImageAnalyzer {
    let fake: FakeAnalyzer
    private let state = Mutex(State())

    private struct State {
        var open = 0
        var widest = 0
        var asked: [ItemID] = []
        var skips: [ItemID: AnalysisSkip] = [:]
        var looks: [ItemID: Double] = [:]
        var before: (@Sendable (Int) async -> Void)?
    }

    init(revision: Int = 2) { fake = FakeAnalyzer(revision: revision) }

    var featurePrintRevision: Int { fake.featurePrintRevision }
    var widest: Int { state.withLock { $0.widest } }
    var requests: Int { asked.count }
    /// The photo of each request, in the order they were made. Two that start together can come either way around.
    var asked: [ItemID] { state.withLock { $0.asked } }
    var skips: [ItemID: AnalysisSkip] { state.withLock { $0.skips } }
    var looks: [ItemID: Double] { state.withLock { $0.looks } }

    func set(look: Double, for item: ItemID) {
        fake.set(look: look, for: item)
        state.withLock { $0.looks[item] = look }
    }
    func set(skip: AnalysisSkip?, for item: ItemID) {
        fake.set(skip: skip, for: item)
        state.withLock { $0.skips[item] = skip }
    }
    /// Runs before each request, with the number it has. Numbers start over here.
    func onRequest(_ action: (@Sendable (Int) async -> Void)?) {
        state.withLock {
            $0.before = action
            $0.asked = []
        }
    }

    func featurePrint(of item: ItemID) async throws(AnalysisSkip) -> any FeaturePrint {
        await enter(item)
        defer { state.withLock { $0.open -= 1 } }
        return try await fake.featurePrint(of: item)
    }

    func scores(of item: ItemID) async throws(AnalysisSkip) -> ImageScores {
        await enter(item)
        defer { state.withLock { $0.open -= 1 } }
        return try await fake.scores(of: item)
    }

    private func enter(_ item: ItemID) async {
        let (action, number) = state.withLock {
            $0.open += 1
            $0.asked.append(item)
            $0.widest = max($0.widest, $0.open)
            return ($0.before, $0.asked.count)
        }
        await action?(number)
    }
}

extension Gates {
    /// The three levels and nothing else.
    static var levelsOnly: Gates {
        var gates = Gates()
        gates.levels = Gates.open.levels
        return gates
    }
}

extension ItemSize {
    static let none = ItemSize(bytes: 0, source: .estimate)
}

extension ItemID {
    /// p007 and the like, which sort by number.
    static func p(_ number: Int) -> ItemID { ItemID("p" + String(repeating: "0", count: 3 - "\(number)".count) + "\(number)") }
}
