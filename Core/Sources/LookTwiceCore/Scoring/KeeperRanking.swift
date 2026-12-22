import CryptoKit
import Foundation

/// The order the keeper rules give the photos of one group.
///
/// Every photo gets a key of the same fields in the same order, and the highest key is the keeper. A field
/// that counted between some photos only could rank A over B, B over C and C over A, so each one counts
/// for the whole group or is equal for all of it.
struct KeeperRanking: Hashable, Sendable {
    /// Best first.
    let ranking: [ItemID]
    /// For each photo but the first, the first field in which the best photo beats it.
    let lostOn: [ItemID: RankField]

    /// - Parameters:
    ///   - scores: what Vision found. If it is missing for one photo, it counts for none.
    ///   - faceBandWidth: nil until the face rule has passed its test.
    init(of photos: [AssetRow], scores: [ItemID: ImageScores], faceBandWidth: Double?) {
        let areScored = photos.allSatisfy { scores[$0.id] != nil }
        // A photo in which one face went undetected would look stronger than it is, so the counts must agree.
        let faceCounts = Set(photos.map { scores[$0.id]?.faces.count ?? 0 })
        let bandWidth = areScored && faceCounts.count == 1 ? faceBandWidth : nil

        let keys = photos.map { row in
            let scores = areScored ? scores[row.id] : nil
            var band = 0.0
            if let bandWidth, let weakest = scores?.faces.min() { band = (weakest / bandWidth).rounded(.down) }
            return Key(
                id: row.id,
                values: [
                    row.state.isFavorite || row.state.isBurstPick ? 1 : 0,
                    row.state.isEdited ? 1 : 0,
                    band,
                    scores?.aesthetics ?? 0,
                    Double(row.pixelWidth * row.pixelHeight),
                    (row.capturedAt ?? .distantPast).timeIntervalSinceReferenceDate,
                ])
        }.sorted { $0.beats($1) }

        ranking = keys.map(\.id)
        lostOn = Dictionary(uniqueKeysWithValues: keys.dropFirst().map { ($0.id, keys[0].lead(over: $0)) })
    }

    private struct Key {
        let id: ItemID
        /// In the order of `RankField`, whose last field is the identifier.
        let values: [Double]

        func lead(over other: Key) -> RankField {
            values.indices.first { values[$0] != other.values[$0] }.map { RankField.allCases[$0] } ?? .identifier
        }

        func beats(_ other: Key) -> Bool {
            for (own, theirs) in zip(values, other.values) where own != theirs { return own > theirs }
            return id > other.id
        }
    }

    /// Names everything a ranking is worked out from. The scores themselves are never stored, so they are
    /// named by the content they belong to.
    static func basis(of photos: [AssetRow], areScored: Bool, faceBandWidth: Double?) -> String {
        var facts = "\(areScored) \(faceBandWidth ?? 0)"
        for row in photos {
            let state = row.state
            facts += "|\(state.isFavorite) \(state.isBurstPick) \(state.isEdited) \(row.pixelWidth) \(row.pixelHeight)"
            facts += " \(row.capturedAt?.timeIntervalSinceReferenceDate ?? 0)"
            facts += " \(state.contentChangedAt?.timeIntervalSinceReferenceDate ?? 0)"
        }
        return SHA256.hash(data: Data(facts.utf8)).hex
    }
}
