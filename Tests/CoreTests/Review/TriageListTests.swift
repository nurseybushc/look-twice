import Bench
import Foundation
import LookTwiceCore
import Testing

@Suite struct TriageListTests {
    var library = ReviewLibrary()
    var gates = Gates()

    private func list(_ kind: TriageList.Kind) -> TriageList? {
        TriageList.all(rows: library.rows, gates: gates).first { $0.kind == kind }
    }

    @Test mutating func sizeDecidesThenTheNewerCaptureThenTheIdentifier() {
        let day = library.calendar.time(2026, 5, 1)
        let videos: [(ItemID, Date?, Int64)] = [
            ("small", day, 1), ("b", day, 7), ("a", day, 7), ("later", day + 1, 7), ("undated", nil, 7),
            ("large", nil, 9),
        ]
        for (id, date, bytes) in videos { library.add(id, at: date, size: .known(bytes)) { $0.media = .video } }
        #expect(list(.videos)?.items == ["large", "later", "a", "b", "undated", "small"])
    }

    @Test mutating func screenRecordingsHaveTheirOwnList() {
        library.add("video") { $0.media = .video }
        library.add("recording") { ($0.media, $0.traits) = (.video, [.screenRecording, .hdr]) }
        library.add("screenshot") { $0.traits = .screenshot }
        library.add("live") { $0.traits = [.live, .depth] }
        library.add("photo")
        #expect(list(.videos)?.items == ["video"])
        #expect(list(.screenRecordings)?.items == ["recording"])
        #expect(list(.screenshots)?.items == ["screenshot"])
        #expect(list(.livePhotos)?.items == ["live"])
    }

    /// One estimate is enough, wherever it stands, and a track size is one too.
    @Test(arguments: [
        ([.exact, .measured], false), ([.exact, .tracks], true), ([.estimate, .exact], true), ([], false),
    ] as [([ItemSize.Source], Bool)])
    func oneEstimateMakesTheOrderAnEstimate(sources: [ItemSize.Source], expected: Bool) {
        var library = library
        for (number, source) in sources.enumerated() {
            library.add(ItemID("\(number)"), size: ItemSize(bytes: Int64(number), source: source)) {
                $0.media = .video
            }
        }
        // Another list's estimate does not count.
        library.add("photo", size: .estimated(1)) { $0.traits = .screenshot }
        #expect(TriageList.all(rows: library.rows, gates: gates).first?.isRankedByEstimate == expected)
    }

    @Test mutating func aClosedGateLeavesOutTheUtilityList() {
        library.add("receipt")
        library.add("screenshot") { $0.traits = .screenshot }
        library.add("person")
        library.add("unscored")
        library.rows["receipt"]!.isUtility = true
        library.rows["screenshot"]!.isUtility = true
        library.rows["person"]!.isUtility = false
        #expect(list(.utility) == nil)
        gates.utilityList = true
        #expect(list(.utility)?.items == ["receipt", "screenshot"])
        #expect(list(.screenshots)?.items == ["screenshot"])
    }

    @Test mutating func aLockOrAProtectionDoesNotKeepAnItemOffItsList() {
        library.queue.locks.copying = "locked"
        library.add("locked") { $0.media = .video }
        library.add("favorite") { ($0.media, $0.isFavorite) = (.video, true) }
        library.add("edited") { ($0.media, $0.isEdited) = (.video, true) }
        library.add("queued") { $0.media = .video }
        library.decide("queued")
        #expect(list(.videos)?.items == ["edited", "favorite", "locked", "queued"])
    }

    @Test func aDecisionIsFiledUnderTheListItWasMadeOn() {
        let sources: [DecisionSource] = [.videos, .screenRecordings, .screenshots, .livePhotos, .utility]
        #expect(TriageList.Kind.allCases.map(\.source) == sources)
    }

    @Test func randomLibrariesMatchANaiveSort() {
        var random = SeededGenerator(seed: 1)
        for _ in 0..<150 {
            let library = ReviewLibrary.random(&random)
            var gates = Gates()
            gates.utilityList = random.chance(0.5)
            let belongs: [TriageList.Kind: (AssetRow) -> Bool] = [
                .videos: { $0.media == .video && !$0.traits.contains(.screenRecording) },
                .screenRecordings: { $0.traits.contains(.screenRecording) },
                .screenshots: { $0.traits.contains(.screenshot) },
                .livePhotos: { $0.traits.contains(.live) },
                .utility: { $0.isUtility == true },
            ]
            let lists = TriageList.all(rows: library.rows, gates: gates)
            #expect(lists.map(\.kind) == TriageList.Kind.allCases.filter { $0 != .utility || gates.utilityList })
            for list in lists {
                let rows = library.rows.values.filter(belongs[list.kind]!)
                #expect(list.isRankedByEstimate == rows.contains { [.estimate, .tracks].contains($0.size.source) })
                #expect(Set(list.items) == Set(rows.map(\.id)))
                #expect(list.items.count == rows.count)
                #expect(list.total == SizeTotal(rows.map(\.size)))
                for (a, b) in zip(list.items, list.items.dropFirst()) {
                    let (a, b) = (library.rows[a]!, library.rows[b]!)
                    let dates = (a.capturedAt ?? .distantPast, b.capturedAt ?? .distantPast)
                    #expect((a.size.bytes, dates.0, b.id) > (b.size.bytes, dates.1, a.id))
                }
            }
        }
    }
}
