import Foundation

/// So many of so many, such as the correct groups among all groups.
struct Share: CustomStringConvertible {
    var part = 0
    var whole = 0

    var value: Double { whole == 0 ? 0 : Double(part) / Double(whole) }
    var description: String { "\(part) of \(whole)" }

    /// The one-sided 95% lower bound of Clopper and Pearson. Were the true share any lower, a result this good would
    /// come up less than one time in twenty.
    var lowerBound: Double {
        guard part > 0 else { return 0 }
        var low = 0.0
        var high = 1.0
        for _ in 0..<60 {
            let share = (low + high) / 2
            // The chance of no miss, of one, and so on up to those there are. In logarithms, because the first of them
            // is too small a number for a large set.
            var logarithm = Double(whole) * log(share)
            var chance = exp(logarithm)
            for misses in 0..<(whole - part) {
                logarithm += log(Double(whole - misses) / Double(misses + 1) * (1 - share) / share)
                chance += exp(logarithm)
            }
            if chance > 0.05 { high = share } else { low = share }
        }
        return low
    }

    var claim: String { "the share is above \(percent(lowerBound)) with 95% confidence" }

    /// How many there have to be for the lower bound to reach a mark when nothing is wrong. No smaller set can.
    static func fewest(toReach mark: Double) -> Int {
        (1...).first { Share(part: $0, whole: $0).lowerBound >= mark }!
    }
}

/// The same in every region, because it goes into a gate's file.
func percent(_ share: Double) -> String { String(format: "%.2f%%", 100 * share) }
