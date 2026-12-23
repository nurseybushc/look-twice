import Bench
import Foundation
import LookTwiceFake
import Testing

@testable import LookTwiceCore

/// Safety rule 2: the last look by itself, at a list that is wrong in one thing. The queue voids most of these lists
/// before Confirm, and this look must not count on that.
@Suite struct RecheckByItself {
    /// `other` was queued against `keeper`, and `video` as replaced by `copy`. Everything is as it was confirmed.
    struct Scene {
        var items: [ItemID: LibraryItem] = [:]
        /// The items of the list, as the final review showed them.
        var shown: [LibraryItem] = [.photo("other"), .video("video")]
        /// Their decisions, as the list froze them.
        var frozen: [ItemID: Decision] = [:]
        var decisions: [ItemID: Decision]
        var pairs = CopyPairs()
        var groups = [PhotoGroup.of("keeper", "other")]
        var locks = Locks.open
        var record: CopyRecord

        init() {
            for item in shown + [.photo("keeper"), .video("copy"), .video("film")] { items[item.id] = item }
            for item in shown { frozen[item.id] = Self.decision(item) }
            let copy = ItemState(items["copy"]!)
            frozen["other"]!.scope = .group(keeper: Support(item: "keeper", state: ItemState(items["keeper"]!)))
            frozen["video"]!.replacedBy = Support(item: "copy", state: copy)
            decisions = frozen
            pairs.add(copy: "copy", original: "video")
            record = Self.record(of: "video", ItemState(items["video"]!), copy)
        }

        /// The user decides on this item by itself, and it is in the list.
        mutating func add(_ item: LibraryItem) {
            items[item.id] = item
            shown.append(item)
            frozen[item.id] = Self.decision(item)
            decisions[item.id] = frozen[item.id]
        }

        static func decision(_ item: LibraryItem) -> Decision {
            Decision(item: item.id, state: ItemState(item), source: .months, decidedAt: .distantPast)
        }

        static func record(of original: ItemID, _ state: ItemState, _ copy: ItemState) -> CopyRecord {
            var record = CopyRecord(
                id: UUID(), original: original, kind: .video1080, startedAt: .distantPast, originalState: state)
            (record.copy, record.check, record.copyState) = ("copy", .passed, copy)
            return record
        }

        func fault() throws -> RecheckFault? {
            let copies = try CopyJournal(MemoryJournal())
            try copies.begin(record)
            let entries = shown.map {
                Snapshot.Entry(decision: frozen[$0.id]!, item: $0, copies: [:], isOnlyVersion: false)
            }
            let list = Snapshot(id: UUID(), entries: entries, supports: [:], needsSharedLibraryTick: false)
            return Recheck(
                list: list, items: items, pairs: pairs, decisions: decisions, groups: groups, locks: locks,
                copies: copies, rules: ContractRules()
            ).fault
        }
    }

    struct Wrong: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let fault: RecheckFault?
        let happen: @Sendable (inout Scene) -> Void

        init(_ what: String, _ fault: RecheckFault?, happen: @escaping @Sendable (inout Scene) -> Void) {
            (testDescription, self.fault, self.happen) = (what, fault, happen)
        }
    }

    @Test(arguments: [
        Wrong("nothing", nil) { _ in },
        Wrong("it is gone", .photoUnavailable("other")) { $0.items["other"] = nil },
        Wrong("it is not as it was shown", .photoChanged("other")) { $0.shown[0].isFavorite = true },
        Wrong("it is not as it was decided on", .photoChanged("other")) {
            $0.frozen["other"]!.state.capturedAt = nil
            $0.decisions = $0.frozen
        },
        Wrong("it is in a burst", .photoChanged("other")) { $0.items["other"]!.burst = "burst" },
        Wrong("it waits for another look", .decisionChanged("other")) {
            $0.frozen["other"]!.stale = .regrouped
            $0.decisions = $0.frozen
        },
        Wrong("it is no longer queued", .decisionChanged("other")) { $0.decisions["other"] = nil },
        Wrong("it is protected", .protected("film")) {
            $0.items["film"]!.isFavorite = true
            $0.add($0.items["film"]!)
        },
        Wrong("it is locked", .locked("other")) { $0.locks.unresolved = ["other"] },
        Wrong("its keeper is gone", .keeperGone("other")) { $0.items["keeper"] = nil },
        Wrong("its keeper changed", .keeperGone("other")) { $0.items["keeper"]!.isFavorite = true },
        Wrong("its keeper is queued", .keeperGone("other")) {
            $0.decisions["keeper"] = Scene.decision($0.items["keeper"]!)
        },
        Wrong("its keeper is in the list", .keeperGone("other")) {
            $0.add($0.items["keeper"]!)
            $0.decisions["keeper"] = nil
        },
        Wrong("its keeper is its copy", .keeperGone("other")) { $0.pairs.add(copy: "keeper", original: "other") },
        Wrong("its copy is gone", .copyNotIntact("video")) { $0.items["copy"] = nil },
        Wrong("its copy changed", .copyNotIntact("video")) { $0.items["copy"]!.modifiedAt = .now },
        Wrong("its copy is queued", .copyNotIntact("video")) {
            $0.decisions["copy"] = Scene.decision($0.items["copy"]!)
        },
        Wrong("its copy has no record", .copyNotIntact("video")) { $0.record.copy = nil },
        Wrong("its copy is one of another video", .copyNotIntact("video")) {
            $0.record = Scene.record(of: "film", ItemState($0.items["film"]!), ItemState($0.items["copy"]!))
        },
        Wrong("its copy is in the list", .pairInBatch("film")) {
            $0.add($0.items["film"]!)
            $0.add(.video("film copy"))
            $0.pairs.add(copy: "film copy", original: "film")
        },
        Wrong("its whole group is in the list", .groupEmptied("a")) {
            $0.add(.photo("a"))
            $0.add(.photo("b"))
            $0.groups.append(.of("a", "b"))
        },
        Wrong("a RAW photo is among the others", .mixesRAW) {
            $0.add(.raw("raw"))
            $0.frozen["raw"]!.overridden = [.raw]
            $0.decisions = $0.frozen
        },
    ])
    func oneThingWrongStopsTheList(wrong: Wrong) throws {
        var scene = Scene()
        wrong.happen(&scene)
        #expect(try scene.fault() == wrong.fault)
    }
}
