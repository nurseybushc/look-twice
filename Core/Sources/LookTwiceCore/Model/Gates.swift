/// Which gated features the build may use. The files under `Gates/` decide, and each one starts closed.
/// A tuned value lives here only while the gate that carries its evidence is open.
public struct Gates: Hashable, Sendable {
    /// Whether a delete request may reach the real library.
    public var realDeletes = false
    /// The threshold of each level that passed its precision test.
    public var levels: [GroupingLevel: Double] = [:]
    /// The width of a face-quality band. nil leaves the field equal for every photo.
    public var faceBandWidth: Double?
    public var onlyHere = false
    public var utilityList = false
    /// For the iOS version this device runs.
    public var rawQueueing = false
    /// For the iOS version this device runs.
    public var burstQueueing = false
    public var copyJobs = false

    public init() {}
    public static let allClosed = Gates()

    /// The levels the setting offers, strict first.
    public var offeredLevels: [GroupingLevel] { GroupingLevel.allCases.filter { levels[$0] != nil } }
}

public enum GroupingLevel: String, Codable, Sendable, CaseIterable {
    case strict, standard, relaxed
}
