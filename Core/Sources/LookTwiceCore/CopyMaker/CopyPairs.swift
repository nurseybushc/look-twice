import Foundation

/// Which items are smaller copies of which. A copy can match more than one original by name.
public struct CopyPairs: Hashable, Sendable {
    public private(set) var originalsByCopy: [ItemID: Set<ItemID>] = [:]
    public private(set) var copiesByOriginal: [ItemID: Set<ItemID>] = [:]

    public init() {}

    /// Reads pairs from file names: a marked copy goes with every item that has the file it names and the
    /// same capture date, to the second.
    public init(namedIn items: some Sequence<LibraryItem>) {
        let marked = items.compactMap { item in
            item.fileName.flatMap { CopyName($0) }.map { (copy: item, original: $0.original) }
        }
        guard !marked.isEmpty else { return }
        let byName = Dictionary(grouping: items.filter { $0.fileName != nil }) { $0.fileName! }
        for (copy, name) in marked {
            for original in byName[name] ?? [] where original.id != copy.id && original.sharesDate(with: copy) {
                add(copy: copy.id, original: original.id)
            }
        }
    }

    public mutating func add(copy: ItemID, original: ItemID) {
        originalsByCopy[copy, default: []].insert(original)
        copiesByOriginal[original, default: []].insert(copy)
    }

    public mutating func add(_ other: CopyPairs) {
        originalsByCopy.merge(other.originalsByCopy) { $0.union($1) }
        copiesByOriginal.merge(other.copiesByOriginal) { $0.union($1) }
    }

    public var isEmpty: Bool { originalsByCopy.isEmpty }

    public func originals(of copy: ItemID) -> Set<ItemID> { originalsByCopy[copy] ?? [] }
    public func copies(of original: ItemID) -> Set<ItemID> { copiesByOriginal[original] ?? [] }
    public func isCopy(_ item: ItemID, of original: ItemID) -> Bool { originals(of: item).contains(original) }

    /// Every item that must never hold a delete decision, or share a batch, together with this one.
    public func partners(of item: ItemID) -> Set<ItemID> { originals(of: item).union(copies(of: item)) }
    public func partners(of items: some Sequence<ItemID>) -> Set<ItemID> {
        items.reduce(into: []) { $0.formUnion(partners(of: $1)) }
    }
}

extension LibraryItem {
    /// The same capture date, to the second, or none for both. Photos may round what a copy was given.
    func sharesDate(with other: LibraryItem) -> Bool {
        guard let a = capturedAt, let b = other.capturedAt else { return capturedAt == other.capturedAt }
        return abs(a.timeIntervalSince(b)) < 1
    }
}
