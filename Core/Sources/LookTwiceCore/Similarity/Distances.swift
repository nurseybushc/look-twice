/// Every distance found so far, and which of them the store has yet to hear of.
///
/// A large library has half a million, so photos are numbered and a pair is two numbers in one.
struct Distances {
    /// So many are saved at a time.
    private static let batch = 500

    private var numbers: [ItemID: Int] = [:]
    private(set) var items: [ItemID] = []
    private var values: [UInt64: Double] = [:]
    /// Pairs measured or dropped since the last save that went through.
    private var unsaved: Set<UInt64> = []
    /// Whether the store holds every distance.
    var isSaved: Bool { unsaved.isEmpty }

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

    /// The first write that fails ends the try, so with no space left it costs one batch and not all there is.
    mutating func save(to store: any Store, revision: Int) throws {
        while !unsaved.isEmpty {
            let batch = Set(unsaved.prefix(Self.batch))
            let dropped = batch.filter { values[$0] == nil }
            if !dropped.isEmpty { try store.remove(distances: Set(dropped.map(pair))) }
            let found = batch.compactMap { key in
                values[key].map { PairDistance(pair: pair(key), distance: $0, revision: revision) }
            }
            if !found.isEmpty { try store.save(distances: found) }
            unsaved.subtract(batch)
        }
    }

    private func pair(_ key: UInt64) -> ItemPair {
        ItemPair(items[Self.numbers(in: key).0], items[Self.numbers(in: key).1])
    }

    private static func key(_ a: Int, _ b: Int) -> UInt64 { UInt64(min(a, b)) << 32 | UInt64(max(a, b)) }
    private static func numbers(in key: UInt64) -> (Int, Int) { (Int(key >> 32), Int(key & 0xffff_ffff)) }
}
