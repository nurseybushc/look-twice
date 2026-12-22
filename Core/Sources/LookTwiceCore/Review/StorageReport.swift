/// The one kind an item counts as. The report and the lists of large items both go by it, so a number in the
/// report is the length of the list it stands for.
public enum ItemCategory: Sendable, CaseIterable {
    /// Every photo that is neither of the next two.
    case photos
    case livePhotos, screenshots
    /// Every video but screen recordings.
    case videos
    case screenRecordings
}

extension AssetRow {
    public var category: ItemCategory {
        if media == .video { return traits.contains(.screenRecording) ? .screenRecordings : .videos }
        if traits.contains(.screenshot) { return .screenshots }
        return traits.contains(.live) ? .livePhotos : .photos
    }
}

/// A number of items and the sum of their sizes. Known and estimated bytes stay apart. The least certain size among
/// them says how certain `size` is, so no screen has to work that out for itself.
public struct SizeTotal: Hashable, Sendable {
    public private(set) var count = 0
    /// Bytes that iOS reported or the app measured.
    public private(set) var knownBytes: Int64 = 0
    public private(set) var estimatedBytes: Int64 = 0
    /// Not the same as `estimatedBytes > 0`: an estimate can come out at nothing.
    public private(set) var hasEstimates = false
    private var hasMeasured = false

    public var size: ItemSize {
        ItemSize(
            bytes: knownBytes + estimatedBytes, source: hasEstimates ? .estimate : hasMeasured ? .measured : .exact)
    }

    public init() {}

    public init(_ sizes: some Sequence<ItemSize>) { for size in sizes { add(size) } }

    mutating func add(_ size: ItemSize) {
        count += 1
        if size.isEstimate {
            estimatedBytes += size.bytes
            hasEstimates = true
        } else {
            knownBytes += size.bytes
            if size.source == .measured { hasMeasured = true }
        }
    }
}

/// How the library divides into kinds, how much of it the queue could delete now, and how far the comparing of
/// photos has come.
public struct StorageReport: Hashable, Sendable {
    /// Every item, each under one category. A category with nothing in it is here too.
    public private(set) var categories: [ItemCategory: SizeTotal] =
        Dictionary(uniqueKeysWithValues: ItemCategory.allCases.map { ($0, SizeTotal()) })
    public private(set) var library = SizeTotal()
    /// The decisions that could be sent: neither stale nor locked.
    public private(set) var queued = SizeTotal()
    public private(set) var coverage = Coverage()

    /// How far the similarity pass has come. The four parts add up to the whole library.
    public struct Coverage: Hashable, Sendable {
        public internal(set) var compared = 0
        public internal(set) var waiting = 0
        public internal(set) var skipped: [AnalysisSkip: Int] = [:]
        /// Videos. Only photos are compared.
        public internal(set) var notApplicable = 0

        public var allSkipped: Int { skipped.values.reduce(0, +) }
    }

    public init(rows: [ItemID: AssetRow], queue: QueueState) {
        for row in rows.values {
            library.add(row.size)
            categories[row.category, default: SizeTotal()].add(row.size)
            switch row.analysis {
            case .analyzed: coverage.compared += 1
            case .pending: coverage.waiting += 1
            case .skipped(let reason): coverage.skipped[reason, default: 0] += 1
            case .notNeeded: coverage.notApplicable += 1
            }
        }
        for decision in queue.decisions.values where decision.stale == nil {
            if let row = rows[decision.item], queue.locks.on(row).isEmpty { queued.add(row.size) }
        }
    }
}
