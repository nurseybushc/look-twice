import Foundation

/// What the analysis found out, reported as it goes so that stopping it loses little.
public struct AnalysisUpdate: Sendable {
    public struct Finding: Hashable, Sendable {
        public var analysis: AssetRow.Analysis?
        public var isUtility: Bool?
        public var faceCount: Int?
        public var size: ItemSize?

        public init(
            analysis: AssetRow.Analysis? = nil, isUtility: Bool? = nil, faceCount: Int? = nil, size: ItemSize? = nil
        ) {
            self.analysis = analysis
            self.isUtility = isUtility
            self.faceCount = faceCount
            self.size = size
        }
    }

    public var findings: [ItemID: Finding] = [:]
    /// Every group as things stand now, bursts included. nil when no group changed.
    public var groups: [PhotoGroup]?

    public init(findings: [ItemID: Finding] = [:], groups: [PhotoGroup]? = nil) {
        self.findings = findings
        self.groups = groups
    }
}

/// Compares photos taken close together and forms the groups.
public actor SimilarityEngine {
    /// What one pass works from.
    public struct Input: Sendable {
        public var rows: [ItemID: AssetRow]
        public var pairs: CopyPairs
        /// nil when no level's gate is open. Bursts are grouped all the same.
        public var level: GroupingLevel?
        /// The groups as the delete queue holds them.
        public var groups: [PhotoGroup]

        public init(rows: [ItemID: AssetRow], pairs: CopyPairs, level: GroupingLevel?, groups: [PhotoGroup]) {
            self.rows = rows
            self.pairs = pairs
            self.level = level
            self.groups = groups
        }
    }

    private let analyzer: any ImageAnalyzer
    private let store: any Store
    private let gates: Gates
    private let conditions: any WorkConditions
    private let rules: ContractRules

    public init(
        analyzer: any ImageAnalyzer, store: any Store, gates: Gates, conditions: any WorkConditions = AlwaysAllowed(),
        rules: ContractRules = ContractRules()
    ) {
        self.analyzer = analyzer
        self.store = store
        self.gates = gates
        self.conditions = conditions
        self.rules = rules
    }

    /// Brings distances and groups up to date with the index. Cancelling keeps what was found so far.
    public func update(_ input: Input, report: @Sendable (AnalysisUpdate) async -> Void) async {}

    /// Erases every distance of an item that is not among these.
    public func forget(except items: Set<ItemID>) {}

    /// Forgets every distance held in memory. The caller has erased the store.
    public func forget() {}
}
