import Foundation

/// The index as the screens read it.
public struct IndexState: Sendable {
    public var rows: [ItemID: AssetRow] = [:]
    /// Items read so far while the library is read from the start.
    public var reading: Reading?

    public struct Reading: Hashable, Sendable {
        public var done: Int
        public var total: Int
    }

    public init() {}
}

/// Keeps one row per item in view. When an item leaves view, for any reason, its row goes.
///
/// What is in memory is always current. A write that fails is tried again with the next one, and until
/// it succeeds `isSaved` is false, so nobody moves the history token past changes the store has missed.
public actor Indexer {
    public nonisolated let state = Broadcast(IndexState())

    private static let batch = 500
    private let library: any PhotoLibrary
    private let store: any Store
    private var rows: [ItemID: AssetRow]
    private var unsaved: Set<ItemID> = []
    /// Every row was forgotten, so what has changed since is not enough to go by.
    private var isForgotten = false

    public init(library: any PhotoLibrary, store: any Store) throws {
        self.library = library
        self.store = store
        rows = Dictionary(uniqueKeysWithValues: try store.rows().map { ($0.id, $0) })
        var loaded = IndexState()
        loaded.rows = rows
        state.send(loaded)
    }

    /// Whether any stored item can still be fetched. true when nothing is stored.
    func reachesLibrary(_ others: Set<ItemID>) -> Bool {
        let known = Array(Set(rows.keys).union(others))
        guard !known.isEmpty else { return true }
        return stride(from: 0, to: known.count, by: Self.batch).contains { start in
            !library.items(Set(known[start..<min(start + Self.batch, known.count)])).isEmpty
        }
    }

    /// Compares every item in view with its row. This is how the index is built the first time, and the
    /// way back whenever Photos cannot say what changed.
    public func reconcile() async {
        isForgotten = false
        let ids = library.identifiers()
        set(Set(rows.keys).subtracting(ids).map { ($0, nil) })
        for start in stride(from: 0, to: ids.count, by: Self.batch) {
            read(Set(ids[start..<min(start + Self.batch, ids.count)]), kinds: [:])
            publish(IndexState.Reading(done: min(start + Self.batch, ids.count), total: ids.count))
            await Task.yield()
        }
        publish()
    }

    /// Reads the items a change touched.
    public func apply(_ touched: Set<ItemID>, kinds: [ItemID: ChangeKind] = [:]) async {
        if isForgotten { return await reconcile() }
        let all = Array(touched)
        for start in stride(from: 0, to: all.count, by: Self.batch) {
            read(Set(all[start..<min(start + Self.batch, all.count)]), kinds: kinds)
        }
        publish()
    }

    /// Stores what the analysis found out about items still in view.
    /// - Parameter seen: the rows the analysis worked from. What it found in a photo that was edited in
    ///   the meantime is about the old content, so it is left out and the photo is looked at again.
    public func record(_ findings: [ItemID: AnalysisUpdate.Finding], about seen: [ItemID: AssetRow]) {
        var changed: [(ItemID, AssetRow?)] = []
        for (id, finding) in findings {
            guard var row = rows[id], let looked = seen[id], !looked.state.contentChanged(by: row.state, kind: nil)
            else { continue }
            if let analysis = finding.analysis { row.analysis = analysis }
            if let isUtility = finding.isUtility { row.isUtility = isUtility }
            if let faceCount = finding.faceCount { row.faceCount = faceCount }
            // What the user had measured stays, also when an estimate that was under way comes in later.
            if let size = finding.size, !size.isEstimate || row.size.isEstimate { row.size = size }
            if row != rows[id] { changed.append((id, row)) }
        }
        guard !changed.isEmpty else { return }
        set(changed)
        publish()
    }

    /// Whether the store holds everything the index knows.
    public var isSaved: Bool { unsaved.isEmpty }

    /// The copy pairs that file names give. Names of ordinary items are read here and not stored.
    public func pairs() -> CopyPairs {
        let copies = rows.values.filter { $0.markedName != nil }
        guard !copies.isEmpty else { return CopyPairs() }
        var candidates = library.items(capturedNear: Set(copies.compactMap(\.capturedAt)))
        if copies.contains(where: { $0.capturedAt == nil }) {
            candidates += library.items(Set(rows.values.filter { $0.capturedAt == nil }.map(\.id))).values
        }
        return CopyPairs(namedIn: candidates)
    }

    /// Forgets the rows of items out of view, without reading the others again.
    public func forgetUnreachable() {
        set(Set(rows.keys).subtracting(library.identifiers()).map { ($0, nil) })
        publish()
    }

    /// Forgets every row held in memory.
    /// - Parameter isStoreErased: if not, what is still in the store goes with the next write.
    func forget(isStoreErased: Bool) {
        unsaved = isStoreErased ? [] : unsaved.union(rows.keys)
        rows = [:]
        isForgotten = true
        publish()
    }

    private func read(_ ids: Set<ItemID>, kinds: [ItemID: ChangeKind]) {
        let found = library.items(ids)
        set(ids.filter { found[$0] == nil && rows[$0] != nil }.map { ($0, nil) })
        set(
            found.values.compactMap { item in
                var row = AssetRow(item, size: SizeProvider.size(of: item))
                if let earlier = rows[item.id], !earlier.state.contentChanged(by: row.state, kind: kinds[item.id]) {
                    row.keepFindings(of: earlier)
                }
                return row == rows[item.id] ? nil : (item.id, row)
            })
    }

    /// Changes rows, then saves these and whatever an earlier write missed. The first write that fails ends the try,
    /// so with no space left a scan does not write everything again with every batch it reads.
    private func set(_ changes: [(ItemID, AssetRow?)]) {
        for (id, row) in changes {
            rows[id] = row
            unsaved.insert(id)
        }
        do {
            while !unsaved.isEmpty {
                let batch = Set(unsaved.prefix(Self.batch))
                let removed = batch.filter { rows[$0] == nil }
                if !removed.isEmpty { try store.remove(rows: removed) }
                let kept = batch.compactMap { rows[$0] }
                if !kept.isEmpty { try store.save(rows: kept) }
                unsaved.subtract(batch)
            }
        } catch {}
    }

    private func publish(_ reading: IndexState.Reading? = nil) {
        var state = IndexState()
        state.rows = rows
        state.reading = reading
        self.state.send(state)
    }
}
