import LookTwiceCore
import Synchronization

/// Stands in for Vision. A photo looks like a point on a line, and two photos are as far apart as their
/// points, so a test can say exactly which photos match.
public final class FakeAnalyzer: ImageAnalyzer, Sendable {
    private struct Print: FeaturePrint {
        let look: Double
        func distance(to other: any FeaturePrint) throws -> Double {
            guard let other = other as? Print else { throw AnalysisSkip.failed }
            return abs(look - other.look)
        }
    }

    private struct State {
        var looks: [ItemID: Double] = [:]
        var scores: [ItemID: ImageScores] = [:]
        var skips: [ItemID: AnalysisSkip] = [:]
        var printed: [ItemID] = []
        var scored: [ItemID] = []
    }

    public let featurePrintRevision: Int
    private let state = Mutex(State())

    public init(revision: Int = 2) { featurePrintRevision = revision }

    /// Where a photo sits on the line. Photos without a place are far from everything.
    public func set(look: Double, for item: ItemID) { state.withLock { $0.looks[item] = look } }
    public func set(_ scores: ImageScores, for item: ItemID) { state.withLock { $0.scores[item] = scores } }
    /// Makes an item look and score like another one, as a copy does, or the same item under a new identifier.
    public func set(_ item: ItemID, like other: ItemID) {
        state.withLock {
            $0.looks[item] = $0.looks[other]
            $0.scores[item] = $0.scores[other]
        }
    }
    /// Makes both requests fail for a photo, or work again.
    public func set(skip: AnalysisSkip?, for item: ItemID) { state.withLock { $0.skips[item] = skip } }

    /// Every feature print computed so far, in order.
    public var printed: [ItemID] { state.withLock { $0.printed } }
    public var scored: [ItemID] { state.withLock { $0.scored } }
    public func resetCounts() {
        state.withLock {
            $0.printed = []
            $0.scored = []
        }
    }

    public func featurePrint(of item: ItemID) async throws(AnalysisSkip) -> any FeaturePrint {
        let (skip, look) = state.withLock { state in
            state.printed.append(item)
            // Without a look of its own a photo is like no other.
            let place = item.rawValue.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) % 1_000_003 }
            return (state.skips[item], state.looks[item] ?? Double(place) + 1000)
        }
        if let skip { throw skip }
        return Print(look: look)
    }

    public func scores(of item: ItemID) async throws(AnalysisSkip) -> ImageScores {
        let (skip, scores) = state.withLock { state in
            state.scored.append(item)
            return (state.skips[item], state.scores[item] ?? ImageScores(aesthetics: 0))
        }
        if let skip { throw skip }
        return scores
    }
}
