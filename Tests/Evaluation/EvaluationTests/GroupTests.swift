import Bench
import Foundation
import Testing

@testable import LookTwiceCore
@testable import evaluate

/// What has to hold for every group the app could show, whatever the photos and whatever the numbers.
@Suite struct GroupTests {
    @Test(arguments: HandmadeSet.seeds)
    func everyGroupOfAMadeUpSetKeepsTheRules(seed: UInt64) async throws {
        try await lookAtEveryGroup(of: HandmadeSet.random(seed).measured(), under: HandmadeSet.thresholds)
    }

    /// Both sets of a person, as soon as they are here.
    @Test(arguments: EvaluationFolder.Part.allCases.filter { Evaluate.folder.has("measurement.json", of: $0) })
    func everyGroupOfAPhotoSetKeepsTheRules(part: EvaluationFolder.Part) async throws {
        let set = try Evaluate.folder.photoSet(part)
        try await lookAtEveryGroup(of: set, under: set.thresholds)
    }

    private func lookAtEveryGroup(of set: PhotoSet, under thresholds: [Double]) async throws {
        for faceBandWidth in [nil, 0.15] {
            // Most groups are there again under the next threshold.
            var seen: Set<PhotoGroup.ID> = []
            for threshold in thresholds {
                let groups = try await set.groups(under: threshold, faceBandWidth: faceBandWidth)
                // A new queue each time, because one remembers the keepers a user chose.
                let bench = QueueBench()
                for photo in set.measured.photos { bench.library.add(photo.item) }
                let queue = try await bench.launch()
                await queue.update(groups: groups)
                for group in groups where seen.insert(group.id).inserted {
                    lookAtRanking(of: group, set, faceBandWidth)
                    try await lookAtQueueing(group, set, queue)
                }
            }
            #expect(!seen.isEmpty)
        }
    }

    /// The members come in any order and the ranking stays. Of any two photos the one ranked first wins the first
    /// field in which they differ, so no three go round in a loop, and each line names the field the keeper wins.
    private func lookAtRanking(of group: PhotoGroup, _ set: PhotoSet, _ faceBandWidth: Double?) {
        let photos = Dictionary(
            uniqueKeysWithValues: set.measured.photos.filter { group.members.contains($0.id) }.map { ($0.id, $0) })
        let scores = photos.compactMapValues(\.scores)
        for _ in 0..<5 {
            let again = KeeperRanking(
                of: group.members.shuffled().map { set.rows[$0]! }, scores: scores, faceBandWidth: faceBandWidth)
            #expect(again.ranking == group.ranking && again.lostOn == group.lostOn)
        }

        // A score that one photo lacks counts for none, and neither do faces unless all photos show as many.
        let areScored = scores.count == photos.count
        let band = Set(scores.values.map(\.faces.count)).count == 1 ? faceBandWidth : nil
        func isMarked(_ photo: MeasuredSet.Photo) -> Double { photo.isFavorite || photo.isBurstPick ? 1 : 0 }
        func weakestFace(_ photo: MeasuredSet.Photo) -> Double {
            guard areScored, let band, let weakest = photo.faces?.min() else { return 0 }
            return (weakest / band).rounded(.down)
        }
        let fields: [(RankField, (MeasuredSet.Photo) -> Double)] = [
            (.marked, isMarked), (.edited, { $0.isEdited ? 1 : 0 }), (.faces, weakestFace),
            (.aesthetics, { areScored ? $0.aesthetics! : 0 }), (.pixels, { Double($0.width * $0.height) }),
            (.captureTime, { $0.capturedAt!.timeIntervalSinceReferenceDate }),
        ]
        let ranked = group.ranking.map { photos[$0]! }
        for (place, better) in ranked.enumerated() {
            for worse in ranked.dropFirst(place + 1) {
                let deciding = fields.first { $0.1(better) != $0.1(worse) }
                #expect(deciding.map { $0.1(better) > $0.1(worse) } ?? (better.file > worse.file))
                if place == 0 { #expect(group.reason(for: worse.id) == .field(deciding?.0 ?? .identifier)) }
            }
        }
        #expect(group.keeper == group.ranking[0] && group.reason(for: group.keeper) == nil)
        #expect(group.reason == group.reason(for: group.ranking[1]))
    }

    /// Queue the others takes all the photos a set counts as removable, and no protected one.
    private func lookAtQueueing(_ group: PhotoGroup, _ set: PhotoSet, _ queue: DeleteQueue) async throws {
        let queued = try await queue.queueOthers(in: group.id).queued
        #expect(queued.count == set.removable(group.members))
        #expect(queued.allSatisfy { set.rows[$0]!.state.protections.isEmpty })

        let chosen = try #require(group.members.randomElement())
        try await queue.makeKeeper(chosen, in: group.id)
        let after = try #require(queue.updates.value.groups.first { $0.id == group.id })
        guard chosen != group.keeper else { return }
        #expect(after.reason == .chosenByUser)
        #expect(after.members.allSatisfy { after.reason(for: $0) == (chosen == $0 ? nil : .chosenByUser) })
    }
}
