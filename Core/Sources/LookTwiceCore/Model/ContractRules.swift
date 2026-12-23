/// The fourteen rules of the safety contract and the copy contract. `CLAUDE.md` carries their full text.
public enum ContractRule: String, CaseIterable, Sendable {
    // Safety contract
    case confirmedSnapshotOnly = "S1"
    case recheckBeforeSending = "S2"
    case snapshotUsedOnce = "S3"
    case keeperStays = "S4"
    case locksAndProtections = "S5"
    case oneAttemptAtATime = "S6"
    case copyIntactAndPairsApart = "S7"
    // Copy contract
    case copyOnlyAdds = "C1"
    case journaledBeforeSaved = "C2"
    case savedCopiesStay = "C3"
    case replacementPassedBothChecks = "C4"
    case pairNeverBothQueued = "C5"
    case oneJobWithFullAccess = "C6"
    case copyNamesItsOriginal = "C7"
}

/// Which rules hold. That is all of them, always, outside a build made to test the tests.
///
/// With the `RuleSwitches` package trait a rule can be switched off, and then the checker has to report a
/// violation. A rule nobody misses is a rule nobody tests. The app never enables the trait.
public struct ContractRules: Sendable {
    #if RuleSwitches
    public var switchedOff: Set<ContractRule>
    public init(switchedOff: Set<ContractRule> = []) { self.switchedOff = switchedOff }
    func hold(_ rule: ContractRule) -> Bool { !switchedOff.contains(rule) }
    #else
    public init() {}
    func hold(_ rule: ContractRule) -> Bool { true }
    #endif
}
