/// What cannot be queued right now, and why. The queue, the recheck and the screens all ask here.
public struct Locks: Hashable, Sendable {
    /// The device delete matrix has passed for RAW photos on this iOS version.
    public var allowsRAW = false
    /// The device delete matrix has passed for bursts on this iOS version.
    public var allowsBursts = false
    /// The photos of the request whose outcome is unknown.
    public var unresolved: Set<ItemID> = []
    /// The other half of each copy pair in that request.
    public var otherHalves: Set<ItemID> = []
    /// The original a copy is being made of.
    public var copying: ItemID?

    public init() {}

    public func on(_ item: ItemID, isRAW: Bool, isBurst: Bool) -> Set<Lock> {
        var locks: Set<Lock> = []
        if isRAW && !allowsRAW { locks.insert(.rawUntested) }
        if isBurst && !allowsBursts { locks.insert(.burstUntested) }
        if unresolved.contains(item) { locks.insert(.unresolvedAttempt) }
        if otherHalves.contains(item) { locks.insert(.otherHalfUnresolved) }
        if copying == item { locks.insert(.copyJob) }
        return locks
    }

    public func on(_ item: LibraryItem) -> Set<Lock> { on(item.id, isRAW: item.isRAW, isBurst: item.burst != nil) }
    public func on(_ row: AssetRow) -> Set<Lock> { on(row.id, isRAW: row.state.isRAW, isBurst: row.burst != nil) }
}
