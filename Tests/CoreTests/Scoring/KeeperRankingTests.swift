import Bench
import Foundation
import LookTwiceFake
import Testing

@testable import LookTwiceCore

/// Which photo of a group is suggested as its keeper, and why.
@Suite struct KeeperRankingTests {
    /// What the ranking looks at, best value first in each field.
    private struct Photo {
        var id: ItemID
        var isMarked = false
        var isEdited = false
        var faces: [Double] = []
        var aesthetics = 0.0
        var pixels = 1000
        var second = 0.0

        var row: AssetRow {
            var item = LibraryItem.photo(id, at: second, favorite: isMarked)
            item.isEdited = isEdited
            item.pixelWidth = pixels
            item.pixelHeight = 1
            return AssetRow(item, size: .none)
        }
    }

    private func rank(_ photos: [Photo], bandWidth: Double? = 0.1) -> KeeperRanking {
        KeeperRanking(
            of: photos.map(\.row),
            scores: Dictionary(
                uniqueKeysWithValues: photos.map { ($0.id, ImageScores(aesthetics: $0.aesthetics, faces: $0.faces)) }),
            faceBandWidth: bandWidth)
    }

    /// The first field in which two photos differ decides, whatever the later ones say.
    @Test(arguments: RankField.allCases)
    func eachFieldComesBeforeTheNext(field: RankField) {
        // b wins on this field, and a on every one after it.
        var a = Photo(id: "z", faces: [0.5])
        var b = Photo(id: "z", faces: [0.5])
        for later in RankField.allCases.drop(while: { $0 != field }) {
            func improve(_ photo: inout Photo) {
                switch later {
                case .marked: photo.isMarked = true
                case .edited: photo.isEdited = true
                case .faces: photo.faces = [0.95]
                case .aesthetics: photo.aesthetics = 1
                case .pixels: photo.pixels = 2000
                case .captureTime: photo.second = 9
                case .identifier: break
                }
            }
            if later == field { improve(&b) } else { improve(&a) }
        }
        (a.id, b.id) = field == .identifier ? ("a", "b") : ("b", "a")
        for photos in [[a, b], [b, a]] {
            let ranked = rank(photos)
            #expect(ranked.ranking == [b.id, a.id])
            #expect(ranked.lostOn == [a.id: field])
        }
    }

    /// With a margin between scores in place of bands, these three would beat each other in a circle.
    @Test func threeOneFacePhotosHaveNoLoop() {
        let photos = [
            Photo(id: "a", faces: [0.8], aesthetics: 0.2), Photo(id: "b", faces: [0.7], aesthetics: 0.5),
            Photo(id: "c", faces: [0.6], aesthetics: 0.8),
        ]
        for bandWidth in [nil, 0.05, 0.1, 0.15, 0.25, 1] {
            let whole = rank(photos, bandWidth: bandWidth).ranking
            for (first, second) in [(0, 1), (1, 2), (0, 2)] {
                let two = rank([photos[first], photos[second]], bandWidth: bandWidth).ranking
                #expect(two == whole.filter(two.contains), "band width \(bandWidth ?? 0)")
            }
        }
    }

    /// The weakest face counts, and only where every photo shows the same number of faces.
    @Test func theFaceBandCountsForTheWholeGroupOrForNobody() {
        let sharp = Photo(id: "sharp", faces: [0.9, 0.85], aesthetics: 0.1)
        let blurred = Photo(id: "blurred", faces: [0.95, 0.2], aesthetics: 0.9)
        #expect(rank([sharp, blurred]).ranking == ["sharp", "blurred"])
        #expect(rank([sharp, blurred]).lostOn == ["blurred": .faces])
        #expect(rank([sharp, blurred], bandWidth: nil).ranking == ["blurred", "sharp"])
        // One face went undetected in a third photo.
        let missed = Photo(id: "missed", faces: [0.99])
        #expect(rank([sharp, blurred, missed]).ranking == ["blurred", "sharp", "missed"])
        let empty = Photo(id: "empty")
        #expect(rank([sharp, blurred, empty]).ranking.first == "blurred")
        // Two scores inside one band rank the same.
        #expect(rank([Photo(id: "a", faces: [0.81]), Photo(id: "b", faces: [0.89])]).lostOn == ["a": .identifier])
    }

    @Test func aPickInsideABurstRanksLikeAFavorite() {
        var pick = Photo(id: "a").row
        pick.state.isBurstPick = true
        let ranked = KeeperRanking(of: [Photo(id: "b", aesthetics: 1).row, pick], scores: [:], faceBandWidth: nil)
        #expect(ranked.ranking == ["a", "b"] && ranked.lostOn == ["b": .marked])
    }

    /// The same keeper, order and lines for the members in any order, no loop among any three photos, and
    /// every line names the first field in which the keeper is better.
    @Test(arguments: 0..<500)
    func anyOrderGivesTheSameRanking(seed: Int) {
        var random = SeededGenerator(seed: UInt64(seed))
        let bandWidth = [nil, 0.1, 0.25].randomElement(using: &random)!
        let faceCount = Int.random(in: 0...2, using: &random)
        // Few values per field, so that ties are common and every field gets to decide.
        let photos = (0..<Int.random(in: 2...11, using: &random)).map { number in
            Photo(
                id: .p(number), isMarked: Int.random(in: 0..<4, using: &random) == 0,
                isEdited: Int.random(in: 0..<4, using: &random) == 0,
                faces: (0..<faceCount).map { _ in Double.random(in: 0.5...1, using: &random) },
                aesthetics: Double(Int.random(in: 0..<3, using: &random)),
                pixels: [1000, 2000].randomElement(using: &random)!, second: Double(Int.random(in: 0..<3, using: &random)))
        }
        let ranked = rank(photos, bandWidth: bandWidth)
        for _ in 0..<5 { #expect(rank(photos.shuffled(using: &random), bandWidth: bandWidth) == ranked) }

        // In pairs the order is the same, as no photo in between can change who is better.
        for a in photos {
            for b in photos where a.id != b.id {
                let two = rank([a, b], bandWidth: bandWidth).ranking
                #expect(two == ranked.ranking.filter(two.contains))
            }
        }

        func field(_ best: Photo, _ other: Photo) -> RankField {
            func band(_ photo: Photo) -> Int { bandWidth.map { Int((photo.faces.min() ?? 0) / $0) } ?? 0 }
            if best.isMarked != other.isMarked { return .marked }
            if best.isEdited != other.isEdited { return .edited }
            if band(best) != band(other) { return .faces }
            if best.aesthetics != other.aesthetics { return .aesthetics }
            if best.pixels != other.pixels { return .pixels }
            return best.second != other.second ? .captureTime : .identifier
        }
        let best = photos.first { $0.id == ranked.ranking[0] }!
        let others = photos.filter { $0.id != best.id }
        #expect(ranked.lostOn == Dictionary(uniqueKeysWithValues: others.map { ($0.id, field(best, $0)) }))

        // The line of the group is the line of its runner-up, and a keeper the user chose has its own.
        let group = PhotoGroup(
            kind: .burst("one"), members: photos.map(\.id), ranking: ranked.ranking, lostOn: ranked.lostOn)
        #expect(group.reason == group.reason(for: ranked.ranking[1]))
        #expect(group.reason(for: best.id) == nil)
    }
}
