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
