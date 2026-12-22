/// Every distance found so far, and which of them the store has yet to hear of.
///
/// A large library has half a million, so photos are numbered and a pair is two numbers in one.
struct Distances {
    private var numbers: [ItemID: Int] = [:]
    private(set) var items: [ItemID] = []
    private var values: [UInt64: Double] = [:]
    /// Pairs measured or dropped since the last save that went through.
    private var unsaved: Set<UInt64> = []

    /// Number the photos in view before loading, and the identifiers read from the store are not kept.
    mutating func number(_ item: ItemID) -> Int {
        if let known = numbers[item] { return known }
        numbers[item] = items.count
        items.append(item)
        return items.count - 1
    }

    func known(_ item: ItemID) -> Int? { numbers[item] }

    subscript(a: Int, b: Int) -> Double? {
        get { values[Self.key(a, b)] }
        set {
            values[Self.key(a, b)] = newValue
            unsaved.insert(Self.key(a, b))
        }
    }

    /// Drops every distance that does not count any more.
    mutating func keep(where counts: (Int, Int) -> Bool) {
        for key in values.keys.filter({ !counts(Self.numbers(in: $0).0, Self.numbers(in: $0).1) }) {
            values[key] = nil
            unsaved.insert(key)
        }
    }

    mutating func load(from store: any Store, revision: Int) throws {
        for stored in try store.distances() {
            let key = Self.key(number(stored.pair.first), number(stored.pair.second))
            if stored.revision != revision {
                unsaved.insert(key)
            } else if values[key] == nil {
                values[key] = stored.distance
            }
        }
    }

    mutating func save(to store: any Store, revision: Int) throws {
        guard !unsaved.isEmpty else { return }
        let dropped = unsaved.filter { values[$0] == nil }
        if !dropped.isEmpty { try store.remove(distances: Set(dropped.map(pair))) }
        let found = unsaved.compactMap { key in
            values[key].map { PairDistance(pair: pair(key), distance: $0, revision: revision) }
        }
        if !found.isEmpty { try store.save(distances: found) }
        unsaved = []
    }

    private func pair(_ key: UInt64) -> ItemPair {
        ItemPair(items[Self.numbers(in: key).0], items[Self.numbers(in: key).1])
    }

    private static func key(_ a: Int, _ b: Int) -> UInt64 { UInt64(min(a, b)) << 32 | UInt64(max(a, b)) }
    private static func numbers(in key: UInt64) -> (Int, Int) { (Int(key >> 32), Int(key & 0xffff_ffff)) }
}
