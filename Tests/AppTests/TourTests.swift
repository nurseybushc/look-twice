import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

@testable import LookTwice

/// What the sample tour offers. Its photos look alike by made-up numbers, so it has thresholds of its own for them.
@Suite(.timeLimit(.minutes(5))) struct TourTests {
    /// Every gate open, with values that fit no sample photo.
    private var everything: Gates {
        var gates = Gates()
        gates.realDeletes = true
        gates.levels = [.strict: 11, .standard: 12, .relaxed: 13]
        gates.faceBandWidth = 14
        (gates.onlyHere, gates.utilityList, gates.rawQueueing) = (true, true, true)
        (gates.burstQueueing, gates.copyJobs) = (true, true)
        return gates
    }

    @Test func itOffersNothingThatTheAppDoesNot() throws {
        let manifest = try SampleManifest.load()
        #expect(manifest.gates(offering: .allClosed) == .allClosed)
        var oneLevel = Gates()
        oneLevel.levels = [.strict: 11]
        #expect(manifest.gates(offering: oneLevel).offeredLevels == [.strict])
        #expect(manifest.gates(offering: oneLevel).faceBandWidth == nil)
    }

    @Test func itOffersEverythingThatTheAppDoesWithThresholdsOfItsOwn() throws {
        let manifest = try SampleManifest.load()
        var tour = manifest.gates(offering: everything)
        #expect(tour.offeredLevels == GroupingLevel.allCases)
        for level in GroupingLevel.allCases { #expect(tour.levels[level] == manifest.levels?[level.rawValue]) }
        #expect(tour.faceBandWidth != nil)
        #expect(tour.faceBandWidth == manifest.faceBandWidth)
        // The rest is the same.
        (tour.levels, tour.faceBandWidth) = (everything.levels, everything.faceBandWidth)
        #expect(tour == everything)
    }

    @Test func aLevelWithoutAThresholdForTheSamplePhotosIsNotOffered() throws {
        var manifest = try SampleManifest.load()
        manifest.levels?["standard"] = nil
        #expect(manifest.gates(offering: everything).offeredLevels == [.strict, .relaxed])
        manifest.levels = nil
        manifest.faceBandWidth = nil
        #expect(manifest.gates(offering: everything).offeredLevels.isEmpty)
        #expect(manifest.gates(offering: everything).faceBandWidth == nil)
    }

    @Test func itGoesByTheGatesOfThisBuild() throws {
        let build = Gates(builtIn: Bundle.main.url(forResource: "Gates", withExtension: "json"))
        let manifest = try SampleManifest.load()
        #expect(SampleLibrary.gates(for: manifest) == manifest.gates(offering: build))
    }

    /// The thresholds and the looks stand in one file, and have to fit each other.
    @Test func aLooserLevelPutsMoreSamplePhotosIntoGroups() async throws {
        var grouped: [Int] = []
        for level in GroupingLevel.allCases {
            var photos = try await OwnPhotos()
            var gates = Gates()
            gates.levels = [level: 11]
            photos.gates = try SampleManifest.load().gates(offering: gates)
            let session = try await photos.session()
            await session.start()
            await session.engine.finishWork()
            let groups = session.engine.queue.updates.value.groups.filter { $0.kind == .lookAlike(level) }
            grouped.append(groups.reduce(0) { $0 + $1.members.count })
        }
        #expect(grouped[0] > 0)
        #expect(grouped[0] < grouped[1])
        #expect(grouped[1] < grouped[2])
    }
}
