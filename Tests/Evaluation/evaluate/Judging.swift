import LookTwiceCore

/// What a test has to reach before its gate may open. The app has no use for these numbers.
enum PassMark {
    /// For the lower bound on how many groups of a level are correct.
    static let precision = 0.95
    /// The photos a set has to offer before Standard's usefulness counts for anything.
    static let offered = 100
    /// The Only here lines a set has to show, and how many of them have to be right.
    static let onlyHereLines = 20
    static let onlyHere = 0.8
    /// For the lower bound on how many photos with the utility flag are utility images.
    static let utility = 0.9
}

/// The numbers to judge: what a person froze after tuning, or what the open gates hold.
struct Settings: Decodable, CustomStringConvertible {
    /// The threshold of each level.
    var levels: [GroupingLevel: Double]
    var faceBandWidth: Double?
    var usefulnessFloor: Double?

    var description: String {
        let thresholds = GroupingLevel.allCases.compactMap { level in levels[level].map { "\(level.rawValue) \($0)" } }
        let others = [("usefulness floor", usefulnessFloor), ("face band", faceBandWidth)].compactMap { name, number in
            number.map { "\(name) \($0)" }
        }
        return (thresholds + others).joined(separator: ", ")
            + ", each photo against the next \(StartingValues.neighborLimit)"
            + " within \(Int(StartingValues.neighborWindow)) seconds"
    }
}

// In a JSON object the levels are the keys. An unknown one is an error.
extension GroupingLevel: @retroactive CodingKeyRepresentable {}

/// How the groups of one setting compare with the labels.
struct Tally {
    var correct = Share()
    var wrong: [[ItemID]] = []
    var mixed: [[ItemID]] = []
    var surfaced = Share()
    /// Pairs of look-alikes that are in one group, among all there are.
    var pairs = Share()
}

extension PhotoSet {
    /// A group is correct only when any two of its photos are labeled look-alikes.
    func isCorrect(_ group: [ItemID]) -> Bool {
        let lookAlikes = Set(group.map { labels[$0]?.lookAlikes })
        return lookAlikes.count == 1 && !lookAlikes.contains(nil)
    }

    /// How many of some look-alikes a person can queue without an override: all that nothing protects, but one of them
    /// has to stay. A protected photo stays anyway, and it ranks first, so it is the keeper too.
    func removable(_ photos: [ItemID]) -> Int {
        let free = photos.filter { rows[$0]!.state.protections.isEmpty }.count
        return free == photos.count ? free - 1 : free
    }

    func tally(_ groups: [[ItemID]]) -> Tally {
        func pairs(_ count: Int) -> Int { count * (count - 1) / 2 }
        var tally = Tally()
        for photos in lookAlikes(among: Array(labels.keys)) {
            tally.surfaced.whole += removable(photos)
            tally.pairs.whole += pairs(photos.count)
        }
        for group in groups {
            tally.correct.whole += 1
            if isCorrect(group) {
                tally.correct.part += 1
                tally.surfaced.part += removable(group)
            } else {
                tally.wrong.append(group)
            }
            if Set(group.map { labels[$0]?.scene }).count > 1 { tally.mixed.append(group) }
            for photos in lookAlikes(among: group) { tally.pairs.part += pairs(photos.count) }
        }
        return tally
    }

    private func lookAlikes(among photos: [ItemID]) -> [[ItemID]] {
        Dictionary(grouping: photos.filter { labels[$0]?.lookAlikes != nil }) { labels[$0]!.lookAlikes! }.map(\.value)
    }

    /// Of the correct groups with a photo a person would keep, how many suggest that one.
    func agreement(_ groups: [PhotoGroup]) -> Share {
        let known = groups.filter { group in
            isCorrect(group.members) && group.members.contains { labels[$0]!.isKeeper }
        }
        return Share(part: known.filter { labels[$0.keeper]!.isKeeper }.count, whole: known.count)
    }
}
