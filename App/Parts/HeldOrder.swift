import LookTwiceCore

/// The order of a list while the user is in it. Photos and groups come in all the time, and a row that slipped
/// away under a finger would hand the tap to another one.
nonisolated struct HeldOrder<ID: Hashable> {
    private(set) var ids: [ID] = []
    /// How often a row has given its place to another one.
    private(set) var moves = 0
    /// What each group was made of when it came in.
    private var photos: [ID: [ItemID]] = [:]

    /// What was there keeps its place, what is gone leaves, and what is new goes to the end.
    /// - Parameter photosOf: The photos of a group. One that was put together anew takes the place of the group
    ///   its photos were in.
    mutating func take(_ now: [ID], photosOf: ((ID) -> [ItemID])? = nil) {
        let before = Set(ids), present = Set(now)
        let new = now.filter { !before.contains($0) }
        var home: [ItemID: ID] = [:]
        if let photosOf {
            for id in new.reversed() {
                photos[id] = photosOf(id)
                for photo in photos[id] ?? [] { home[photo] = id }
            }
        }
        var placed: Set<ID> = []
        var held: [ID] = []
        for id in ids {
            if present.contains(id) {
                held.append(id)
            } else if let next = photos.removeValue(forKey: id)?.lazy.compactMap({ home[$0] })
                .first(where: { !placed.contains($0) }) {
                placed.insert(next)
                held.append(next)
            }
        }
        held += new.filter { !placed.contains($0) }
        if !held.starts(with: ids) { moves += 1 }
        ids = held
    }
}
