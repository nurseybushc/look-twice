import Foundation
import LookTwiceCore

extension PhotoSet {
    /// What each setting would give on this set. A person chooses, and nothing here is a suggestion.
    func tuning() async throws -> String {
        let limit = StartingValues.neighborLimit
        let window = StartingValues.neighborWindow
        let limits =
            stride(from: limit / 2, through: measured.neighborLimit, by: limit / 2).map { ($0, window) }
            + stride(from: window / 2, through: measured.neighborWindow, by: window / 2).filter { $0 != window }
            .map { (limit, $0) }
        // Face scores go from 0 to 1.
        let widths = Array(stride(from: 0.05, through: 0.5, by: 0.05))

        var levels = [["threshold", "correct", "above", "mix scenes", "surfaced", "share", "pairs found"]]
        var reach = [["threshold"] + limits.map { "\($0.0) in \(Int($0.1)) s" }]
        var bands = [["threshold", "no band"] + widths.map { String(format: "%.2f", $0) }]
        for threshold in thresholds {
            let groups = try await groups(under: threshold)
            let name = String(format: "%.3f", threshold)
            let tally = tally(groups.map(\.members))
            levels.append([
                name, "\(tally.correct)", percent(tally.correct.lowerBound), "\(tally.mixed.count)",
                "\(tally.surfaced)", percent(tally.surfaced.value), "\(tally.pairs)",
            ])

            guard Set(groups.map(\.members)) == Set(self.groups(under: threshold, neighbors: limit, seconds: window))
            else { throw Faults(["the app no longer forms the groups of PhotoSet.groups(under:neighbors:seconds:)"]) }
            reach.append(
                [name]
                    + limits.map { neighbors, seconds in
                        let tally = self.tally(self.groups(under: threshold, neighbors: neighbors, seconds: seconds))
                        return String(format: "%.1f%% %d", 100 * tally.surfaced.value, tally.wrong.count)
                    })

            var agreements = [agreement(groups)]
            for width in widths {
                agreements.append(agreement(try await self.groups(under: threshold, faceBandWidth: width)))
            }
            bands.append([name] + agreements.map(\.description))
        }
        return """
            Groups at the app's own limits, the next \(limit) photos within \(Int(window)) seconds. "above" is the \
            lower bound on the share of correct groups.

            \(linedUp(levels))

            The share of removable photos surfaced at other limits, and the number of wrong groups.

            \(linedUp(reach))

            In how many groups the keeper is a person's choice, without the face band and at each width of it.

            \(linedUp(bands))
            """
    }

    /// Twenty distances that matter in this set: with each, another twentieth of the measured look-alikes match.
    var thresholds: [Double] {
        let distances = measured.photos.flatMap { photo in
            photo.distances.filter { isCorrect([photo.id, ItemID($0.key)]) }.values
        }.filter { $0 < .greatestFiniteMagnitude }.sorted()
        guard !distances.isEmpty else { return [] }
        // The next thousandth, because a distance has to be under the threshold.
        let steps = (1...20).map { ((distances[(distances.count * $0 - 1) / 20] * 1000).rounded(.down) + 1) / 1000 }
        return Set(steps).sorted()
    }
}

/// Puts the cells of each column under each other.
private func linedUp(_ rows: [[String]]) -> String {
    let widths = rows[0].indices.map { column in rows.map { $0[column].count }.max()! }
    return rows.map { row in
        zip(row, widths).map { String(repeating: " ", count: $1 - $0.count) + $0 }.joined(separator: "   ")
    }.joined(separator: "\n")
}
