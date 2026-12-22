import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Synchronization
import Testing

@testable import evaluate

/// From the photos on a device to the groups rebuilt from the file it attaches.
@Suite struct MeasuringTests {
    /// The groups the app's engine forms on the photos themselves.
    private func appGroups(_ set: HandmadeSet, under threshold: Double, faceBandWidth: Double?) async -> [PhotoGroup] {
        var gates = Gates()
        gates.levels = [.standard: threshold]
        gates.faceBandWidth = faceBandWidth
        let engine = SimilarityEngine(analyzer: set.analyzer, store: MemoryStore(), gates: gates)
        let rows = set.items.map { AssetRow($0, size: ItemSize(bytes: 0, source: .estimate)) }
        let groups = Mutex<[PhotoGroup]>([])
        await engine.update(
            .init(
                rows: Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) }), pairs: CopyPairs(), level: .standard,
                groups: [])
        ) { update in
            if let found = update.groups { groups.withLock { $0 = found } }
        }
        return groups.withLock { $0 }.filter { !$0.isBurst }
    }

    @Test(arguments: HandmadeSet.seeds)
    func theGroupsRebuiltFromAMeasurementAreThoseOfTheApp(seed: UInt64) async throws {
        let set = HandmadeSet.random(seed)
        let measured = try await set.measured()
        for threshold in HandmadeSet.thresholds {
            for width in [nil, 0.2] {
                let expected = await appGroups(set, under: threshold, faceBandWidth: width)
                #expect(try await Set(measured.groups(under: threshold, faceBandWidth: width)) == Set(expected))
            }
        }
    }

    /// The tables for other limits come from a walk of their own, which has to be the app's walk.
    @Test(arguments: HandmadeSet.seeds)
    func theWalkForOtherLimitsFormsTheGroupsOfTheAppAtItsOwn(seed: UInt64) async throws {
        let measured = try await HandmadeSet.random(seed).measured()
        for threshold in HandmadeSet.thresholds {
            let groups = measured.groups(
                under: threshold, neighbors: StartingValues.neighborLimit, seconds: StartingValues.neighborWindow)
            #expect(try await Set(groups) == Set(measured.groups(under: threshold).map(\.members)))
        }
    }

    /// The limits themselves are chosen from the measurement, so it shows what comparing more would bring.
    @Test func aPhotoIsComparedThreeTimesAsFarAsInTheAppAndNoFurther() async throws {
        var set = HandmadeSet()
        for number in 0..<40 { set.add("\(number)", at: Double(number), look: Double(number)) }
        // The last second of the window, and the one after it.
        for second in [1000.0, 1180, 1181] { set.add("\(Int(second))", at: second, look: 0) }
        let measured = try await set.measurement()
        #expect(measured.neighborLimit == 3 * StartingValues.neighborLimit)
        #expect(measured.neighborWindow == 3 * StartingValues.neighborWindow)
        let first = try #require(measured.photos.first)
        #expect(first.distances == Dictionary(uniqueKeysWithValues: (1...30).map { ("\($0)", Double($0)) }))
        #expect(measured.photos.first { $0.file == "1000" }?.distances == ["1180": 0])
        #expect(measured.photos.first { $0.file == "1180" }?.distances == ["1181": 0])
    }

    /// In the app the photos around it count their neighbors without it.
    @Test func aPhotoThatCannotBeReadIsNobodysNeighbor() async throws {
        var set = HandmadeSet()
        for number in 0..<40 {
            set.add("\(number)", at: Double(number), look: 0) { if number == 3 { $0.files[0].isRAW = true } }
        }
        set.analyzer.set(skip: .noLocalPreview, for: "2")
        let photos = try await set.measurement().photos
        #expect(photos.map(\.skip) == [nil, nil, .noLocalPreview, .excludedType] + Array(repeating: nil, count: 36))
        #expect(photos[0].distances.keys.sorted() == ([1] + Array(4...32)).map(String.init).sorted())
        #expect(photos[2].distances.isEmpty && photos[2].aesthetics == nil)
        #expect(photos[3].distances.isEmpty && photos[3].faces == nil)
        #expect(set.analyzer.printed.sorted() == (0..<40).filter { $0 != 3 }.map { ItemID("\($0)") }.sorted())
    }
}
