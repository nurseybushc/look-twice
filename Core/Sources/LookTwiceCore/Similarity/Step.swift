import Foundation

/// Photos whose groups change together: one run or more, and the bursts among them.
final class Step {
    /// A photo that takes part in the comparison.
    struct Photo {
        let id: ItemID
        /// Its number in `Distances`.
        let number: Int
        let capturedAt: TimeInterval
        /// Vision has read it with the content it has now.
        var wasRead: Bool
        /// The index knows that it has been compared.
        var isNoted: Bool
        /// Held only while a neighbor may still need it.
        var print: (any FeaturePrint)?
    }

    /// In the order they were taken. Photos of two runs can stand next to each other here, and the time
    /// between them keeps them apart.
    var photos: [Photo]
    /// The photos of each burst, in the order they were taken.
    var bursts: [[AssetRow]]
    /// What the list shows for these photos now. It is replaced in one go, once every new group is ranked.
    var listed: [PhotoGroup] = []
    var isDone = false

    init(photos: [Photo] = [], bursts: [[AssetRow]] = []) {
        self.photos = photos
        self.bursts = bursts
    }

    var count: Int { photos.count + bursts.reduce(0) { $0 + $1.count } }
    var date: TimeInterval {
        photos.first?.capturedAt ?? bursts.first?.first?.capturedAt?.timeIntervalSinceReferenceDate ?? 0
    }
    var items: [ItemID] { photos.map(\.id) + bursts.joined().map(\.id) }

    /// Takes over everything another step has, which leaves that one empty.
    func absorb(_ other: Step) {
        photos += other.photos
        bursts += other.bursts
        listed += other.listed
        other.photos = []
        other.bursts = []
        other.listed = []
    }

    /// The places of the photos this one has to be compared with, its own among them.
    func neighbors(of place: Int) -> ClosedRange<Int> {
        func isNear(_ other: Int) -> Bool {
            photos.indices.contains(other) && abs(other - place) <= StartingValues.neighborLimit
                && abs(photos[other].capturedAt - photos[place].capturedAt) <= StartingValues.neighborWindow
        }
        var first = place
        while isNear(first - 1) { first -= 1 }
        var last = place
        while isNear(last + 1) { last += 1 }
        return first...last
    }

    /// Walks the photos in time order. Each one joins the newest group in which it was compared with every
    /// member and is under the threshold against each. If there is none, it starts a group.
    func grouped(under threshold: Double, by distances: Distances) -> [[ItemID]] {
        var groups: [[Int]] = []
        for place in photos.indices {
            let near = neighbors(of: place)
            let number = photos[place].number
            let home = groups.indices.reversed().prefix { near.contains(groups[$0][0]) }.first { group in
                groups[group].allSatisfy { (distances[photos[$0].number, number] ?? .infinity) < threshold }
            }
            if let home { groups[home].append(place) } else { groups.append([place]) }
        }
        return groups.filter { $0.count > 1 }.map { $0.map { photos[$0].id } }
    }
}

/// Where each photo stands among all that are compared, to tell whether two are close enough for their
/// distance to count.
struct Limits {
    private var places: [(place: Int, capturedAt: TimeInterval)?]

    /// - Parameters:
    ///   - photos: every photo compared, those of one run next to each other and in order.
    ///   - count: how many photos have a number.
    init(_ photos: [Step.Photo], count: Int) {
        places = Array(repeating: nil, count: count)
        for (place, photo) in photos.enumerated() { places[photo.number] = (place, photo.capturedAt) }
    }

    func allow(_ a: Int, _ b: Int) -> Bool {
        guard let a = places[a], let b = places[b] else { return false }
        return abs(a.place - b.place) <= StartingValues.neighborLimit
            && abs(a.capturedAt - b.capturedAt) <= StartingValues.neighborWindow
    }
}
