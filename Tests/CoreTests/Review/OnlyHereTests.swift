import Bench
import LookTwiceCore
import Testing

@Suite struct OnlyHereTests {
    private let group = PhotoGroup.of("keeper", "photo", "other")

    private func line(_ photo: Int?, keeper: Int?, gates: Gates = .open) -> OnlyHere? {
        var library = ReviewLibrary()
        library.add("photo")
        library.add("keeper")
        library.rows["photo"]!.faceCount = photo
        library.rows["keeper"]!.faceCount = keeper
        return OnlyHere("photo", in: group, rows: library.rows, gates: gates)
    }

    @Test func itGivesBothCountsWhenAPhotoShowsMoreFacesThanTheKeeper() throws {
        let line = try #require(line(4, keeper: 3))
        #expect((line.faces, line.keeperFaces) == (4, 3))
        #expect(self.line(1, keeper: 0) != nil)
        #expect(self.line(3, keeper: 3) == nil)
        #expect(self.line(2, keeper: 3) == nil)
    }

    @Test func thereIsNoLineWithoutBothCounts() {
        #expect(line(4, keeper: nil) == nil)
        #expect(line(nil, keeper: 3) == nil)
        #expect(OnlyHere("photo", in: group, rows: [:], gates: .open) == nil)
    }

    @Test func thereIsNoLineWhileItsGateIsClosed() {
        var gates = Gates.open
        gates.onlyHere = false
        #expect(line(4, keeper: 3, gates: gates) == nil)
    }

    @Test func itFollowsTheKeeperTheGroupHasNow() async throws {
        let stage = try await ReviewStage(.photo("a"), .photo("b", at: 100), .photo("c", at: 200))
        await stage.count(["a": 1, "b": 2, "c": 3])
        await stage.engine.queue.update(groups: [.of("a", "b", "c")])
        func lines() throws -> [ItemID: OnlyHere] {
            let group = try #require(stage.queue.groups.first)
            return group.members.reduce(into: [:]) {
                $0[$1] = OnlyHere($1, in: group, rows: stage.rows, gates: stage.engine.gates)
            }
        }
        #expect(try lines().mapValues(\.keeperFaces) == ["b": 1, "c": 1])
        try await stage.engine.queue.makeKeeper("b", in: PhotoGroup.of("a", "b", "c").id)
        #expect(try lines().mapValues(\.keeperFaces) == ["c": 2])
    }

    /// The copy of an original is not a keeper, and a photo queued by itself rests on nothing.
    @Test func theFinalReviewShowsItWhereADeleteRestsOnAKeeper() async throws {
        let stage = try await ReviewStage(
            .photo("a"), .photo("b", at: 100), .photo("c", at: 200), .photo("alone", at: 300), .video("v", at: 400))
        let copy = try await stage.copy("v")
        await stage.count(["a": 1, "b": 2, "c": 1, "alone": 5, "v": 3, copy: 1])
        let queue = stage.engine.queue
        await queue.update(groups: [.of("a", "b", "c")])
        try await queue.queueOthers(in: PhotoGroup.of("a", "b", "c").id)
        try await queue.delete("alone", from: .months)
        try await queue.deleteOriginal(replacedBy: copy)
        let list = try await stage.open("b", "c", "alone", "v")
        let lines = list.entries.map { OnlyHere($0, rows: stage.rows, gates: .open) }
        #expect(lines.map { $0?.faces } == [2, nil, nil, nil])
        #expect(lines[0]?.keeperFaces == 1)
        #expect(OnlyHere(list.entries[0], rows: stage.rows, gates: .allClosed) == nil)
    }
}

extension ReviewStage {
    /// Records what the scorer would have counted.
    fileprivate func count(_ faces: [ItemID: Int]) async {
        await engine.index.record(faces.mapValues { AnalysisUpdate.Finding(faceCount: $0) }, about: rows)
    }
}
