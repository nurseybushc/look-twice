import DriverKit
import Foundation
import LookTwiceCore
import LookTwiceFake

/// Makes up scripts worth playing. It looks at how things stand before it says what happens next, so most events have
/// something to act on. Now and then it does not look, because the app is asked for the impossible too.
struct Generator {
    private var random: SeededGenerator
    /// How many requests iOS holds.
    private var prompts = 0
    /// How many notices may be held back.
    private var late = 0
    private var added = 0
    /// How the app stood when it last ran.
    private var app: Step.App!

    init(seed: Int) { random = SeededGenerator(seed: UInt64(seed)) }

    // MARK: The library

    private typealias Fields = [String: JSON]
    private enum Theme: CaseIterable { case lookAlikes, burst, livePhoto, videos, namedCopies, twins }

    mutating func scenario() -> JSON {
        var themes = Theme.allCases.shuffled(using: &random)
        // Most rules have to do with groups.
        if chance(30) { themes.swapAt(0, themes.firstIndex(of: .lookAlikes)!) }
        var items = themes.prefix(chance(65) ? 2 : 1).flatMap { self.items($0) }
        let access = pick([("full", 88), ("limited", 9), ("none", 3)])
        for index in items.indices {
            if chance(10) { items[index]["favorite"] = true }
            if chance(6) { items[index]["edited"] = true }
            if chance(3) { items[index]["hidden"] = true }
            if access == "limited", chance(20) { items[index]["selected"] = false }
        }
        return [
            "access": .string(access), "shares": .bool(chance(10)),
            "level": .string(pick([("standard", 80), ("strict", 10), ("relaxed", 10)])),
            "gates": [
                "raw": .bool(!chance(15)), "burst": .bool(!chance(15)), "copies": .bool(!chance(4)),
                "levels": chance(4) ? [:] : ["strict": 0.1, "standard": 0.2, "relaxed": 0.3],
                "face_band": chance(15) ? nil : 0.1,
            ],
            "items": .array(items.map(JSON.object)),
        ]
    }

    private mutating func items(_ theme: Theme) -> [Fields] {
        switch theme {
        case .lookAlikes:
            return ["a", "b", "c", "d"].prefix(pick([(2, 25), (3, 45), (4, 30)])).enumerated().map { index, id in
                [
                    "id": .string(id), "time": .number(Double(index)), "look": any(of: [0, 0, 0.05, 0.15, 0.25]),
                    "aesthetics": any(of: [0.2, 0.5, 0.8]), "faces": chance(40) ? [any(of: [0.6, 0.7, 0.8])] : [],
                ]
            }
        case .burst:
            var items: [Fields] = ["r", "s", "t"].prefix(any(of: [2, 3])).enumerated().map { index, id in
                [
                    "id": .string(id), "kind": chance(40) ? "raw" : "photo", "burst": "burst", "look": 1,
                    "time": .number(20 + Double(index)), "pick": .bool(index == 0 && chance(60)),
                ]
            }
            if chance(60) { items.append(["id": "u", "kind": "raw", "time": 30]) }
            return items
        case .livePhoto:
            var items: [Fields] = [["id": "l", "kind": "live", "time": 40, "look": 2]]
            if chance(50) { items.append(["id": "m", "kind": "live", "time": 41, "look": 2.05, "aesthetics": 0.5]) }
            if chance(40) { items.append(copy("lc", of: "l.HEIC", at: 40, look: 2)) }
            return items
        case .videos:
            return [["id": "v", "kind": "video", "time": 60], ["id": "w", "kind": "video", "time": 61]]
        case .namedCopies:
            var items: [Fields] = [["id": "n", "kind": "video", "time": 80], copy("nc", of: "n.MOV", at: 80)]
            if chance(50) { items.append(copy("ncc", of: "looktwice-copy--n.MOV.mov", at: 80)) }
            return items
        case .twins:
            return [
                ["id": "p", "kind": "video", "name": "twin.MOV", "time": 90],
                ["id": "q", "kind": "video", "name": "twin.MOV", "time": chance(70) ? 90 : 91],
                copy("pc", of: "twin.MOV", at: 90),
            ]
        }
    }

    /// An item whose name says that it is a copy.
    private mutating func copy(_ id: String, of name: String, at time: Double, look: Double = -50) -> Fields {
        let isVideo = name.lowercased().hasSuffix(".mov")
        let marker = chance(12) ? "looktwice-copy-edited--" : "looktwice-copy--"
        return [
            "id": .string(id), "kind": isVideo ? "video" : "photo", "time": .number(time), "look": .number(look),
            "name": .string(marker + name + (isVideo ? ".mov" : ".heic")),
        ]
    }

    // MARK: What happens next

    private enum Move: CaseIterable {
        case answer, confirm, freeze, closeReview
        case delete, queueOthers, queueOriginal, keep, makeKeeper, keepAll, unreview
        case copy, endCopy, checkAgain
        case photos, deliver, access, replaceIDs, loseHistory
        case kill, launch, foreground, wait, level, shares
    }

    /// What there is to act on.
    private struct Scene {
        let app: Step.App
        let library: FakeLibrary
        let all: [ItemID]
        let inView: [ItemID: LibraryItem]

        /// Decided, and with nothing against it.
        var standing: [ItemID] { app.decisions.filter { $0.value.stale == nil }.keys.sorted() }
        var undecided: [ItemID] { inView.keys.filter { app.decisions[$0].map { $0.stale != nil } ?? true }.sorted() }
        var grouped: [ItemID] { app.groups.flatMap(\.members) }
        var copyable: [ItemID] { inView.filter { $0.value.media == .video || $0.value.isLive }.keys.sorted() }
        var unchecked: [ItemID] { app.copies.filter { $0.value.standing == .notChecked }.keys.sorted() }
        /// Copies that passed their checks, though something may have changed since.
        var passed: [ItemID] {
            app.copies.filter { ![nil, .notChecked, .failed].contains($0.value.standing) }.keys.sorted()
        }
        func item(_ id: JSON) -> LibraryItem? { id.text.flatMap { inView[ItemID($0)] } }
    }

    mutating func event(after step: Step, in library: FakeLibrary) -> [JSON] {
        if step.event?.first == "confirm", step.app?.sent != nil { prompts += 1 }
        if step.event?.first == "prompt", !step.isRefused { prompts -= 1 }
        if step.app == nil { (prompts, late) = (0, 0) } else { app = step.app }
        let scene = Scene(app: app, library: library, all: step.library, inView: library.items(Set(step.library)))
        return event(chance(3) ? any(of: Move.allCases) : move(after: step, scene), scene)
    }

    private mutating func move(after step: Step, _ scene: Scene) -> Move {
        if step.app == nil {
            return pick([(.launch, 65), (.photos, 30), (.access, 2), (.replaceIDs, 1), (.loseHistory, 1), (.wait, 1)])
        }
        // Between the final review and Confirm it is the library that matters.
        if app.list != nil, chance(60) { return any(of: [.confirm, .photos]) }
        let hasGroups = !app.groups.isEmpty
        // Few people stop after one photo.
        let delete = scene.undecided.isEmpty ? 1 : step.event?.first == "delete" ? 60 : 13
        return pick([
            (.answer, prompts > 0 ? 45 : 0), (.confirm, app.list == nil ? 2 : 25), (.closeReview, 1),
            (.freeze, scene.standing.isEmpty || app.list != nil ? 1 : app.unresolved == nil ? 35 : 6),
            (.delete, delete), (.queueOthers, hasGroups ? 12 : 0), (.makeKeeper, hasGroups ? 4 : 0),
            (.queueOriginal, scene.passed.isEmpty ? min(app.copies.count, 3) : 16),
            (.keep, 3), (.keepAll, 1), (.unreview, 1),
            (.copy, scene.copyable.isEmpty ? 1 : 10), (.endCopy, app.job == nil ? 0 : 25),
            (.checkAgain, scene.unchecked.isEmpty ? 1 : 12),
            (.photos, 24), (.deliver, late > 0 ? 9 : 0), (.access, scene.library.access() == .full ? 2 : 14),
            (.replaceIDs, 1), (.loseHistory, 1),
            (.kill, 2), (.foreground, 2), (.wait, 1), (.level, 2), (.shares, 1),
        ])
    }

    private mutating func event(_ move: Move, _ scene: Scene) -> [JSON] {
        /// Mostly one of these, else any other item, and once in a while none that exists.
        func item(_ preferred: [ItemID]) -> JSON {
            guard !chance(1) else { return "nobody" }
            let some = chance(85) ? preferred.randomElement(using: &random) : nil
            return .string((some ?? scene.all.randomElement(using: &random))?.rawValue ?? "nobody")
        }

        switch move {
        case .answer: return ["prompt", .string(pick([("success", 60), ("refuse", 18), ("error", 12), ("never", 10)]))]
        case .confirm: return ["confirm"]
        case .closeReview: return ["close_review"]
        case .freeze:
            // RAW photos go by themselves, after everything else.
            let raw = scene.standing.filter { scene.inView[$0]?.isRAW == true }
            let others = scene.standing.filter { !raw.contains($0) }
            var chosen = raw + others
            if !raw.isEmpty, !others.isEmpty { chosen = pick([(others, 60), (raw, 20), (chosen, 20)]) }
            if chance(20) { chosen.removeAll { _ in chance(50) } }
            if chance(15) { chosen += scene.all.shuffled(using: &random).prefix(2) }
            return ["freeze", .array(chosen.map { .string($0.rawValue) })]

        case .delete:
            // A second photo of a group matters more than a first one.
            let begun = app.groups.map(\.members).filter { !Set(scene.standing).isDisjoint(with: $0) }
            let mates = scene.undecided.filter(Set(begun.joined()).contains)
            let item = item(mates.isEmpty || chance(30) ? scene.undecided : mates)
            let isProtected = scene.item(item).map { !ItemState($0).protections.isEmpty } ?? false
            return ["delete", item] + (chance(isProtected ? 70 : 5) ? ["override"] : [])
        case .queueOthers: return ["queue_others", item(scene.grouped)]
        case .makeKeeper: return ["make_keeper", item(scene.grouped)]
        case .keepAll: return ["keep_all", item(scene.grouped)]
        case .unreview: return ["unreview", item(app.groups.filter(\.isReviewed).flatMap(\.members))]
        case .keep: return ["keep", item(app.decisions.keys.sorted())]
        case .queueOriginal:
            let copies = scene.passed.isEmpty || chance(20) ? app.copies.keys.sorted() : scene.passed
            return ["queue_original", item(copies)] + (chance(40) ? ["override"] : [])

        case .copy:
            let original = item(scene.copyable), isVideo = scene.item(original)?.media == .video
            let kind: JSON = isVideo != chance(6) ? pick([("1080", 65), ("own", 35)]) : "still"
            let verb = pick([
                ("copy", 50), ("copy_begin", 16), ("copy_killed", 16), ("copy_unjournaled", 7), ("copy_lossy", 11),
            ])
            let moment: JSON = pick([("export", 20), ("request", 20), ("commit", 25), ("saved", 35)])
            return [.string(verb), original, kind] + (chance(30) ? ["override"] : [])
                + (verb == "copy_killed" ? [moment] : [])
        case .endCopy: return ["copy_end"]
        case .checkAgain: return ["check_again", item(scene.unchecked)]

        case .photos: return inPhotos(item(busy()), scene)
        case .deliver:
            late = 0
            return ["deliver"] + (chance(20) ? [item(busy())] : [])
        case .access:
            return [
                "access",
                scene.library.access() == .full
                    ? pick([("limited", 60), ("none", 30), ("full", 10)])
                    : pick([("full", 85), ("limited", 10), ("none", 5)]),
            ]
        case .replaceIDs: return ["replace_ids"]
        case .loseHistory: return ["lose_history"]

        case .kill: return ["kill"]
        case .launch: return ["launch"]
        case .foreground: return ["foreground"]
        case .wait: return ["wait", any(of: [1, 10, 31])]
        case .level: return ["level", any(of: ["strict", "standard", "relaxed"])]
        case .shares: return ["shares", .bool(chance(50))]
        }
    }

    /// The items that something is under way with. While a list is open, it is mostly what its items depend on: their
    /// keepers and copies, and the rest of their groups.
    private mutating func busy() -> [ItemID] {
        let listed = Set((app.list ?? []) + (app.unresolved ?? []))
        let isAboutList = !listed.isEmpty && chance(80)
        let items = isAboutList ? listed : Set(app.decisions.keys).union(app.copies.keys)
        var tied = items.union(items.compactMap { app.decisions[$0]?.restsOn })
        for ties in app.groups.map(\.members) + app.copies.map({ [$0] + $1.originals })
        where !items.isDisjoint(with: ties) { tied.formUnion(ties) }
        let others = tied.subtracting(items)
        return (isAboutList && !others.isEmpty && chance(65) ? others : tied).sorted()
    }

    private mutating func inPhotos(_ item: JSON, _ scene: Scene) -> [JSON] {
        let entries = scene.library.entries
        /// Mostly an item for which the event means something.
        func among(_ isOne: (FakeLibrary.Entry) -> Bool) -> JSON {
            let some = entries.filter { isOne($0.value) }.keys.sorted().randomElement(using: &random)
            return chance(90) ? some.map { .string($0.rawValue) } ?? item : item
        }
        // Confirm may come next, and then the recheck has to find out by itself.
        let isUnderReview = app.list != nil, isLimited = scene.library.access() == .limited
        let verb = pick([
            ("edit", 6), ("revert", 2), ("favorite", 3), ("unfavorite", 2), ("pick", 2), ("unpick", 2),
            ("set_date", 4), ("touch", 4),
            ("rewrite", 2), ("remove", isUnderReview ? 14 : 5), ("hide", isUnderReview ? 10 : 3), ("unhide", 4),
            ("add", 4), ("select", isLimited ? 5 : 1), ("deselect", isLimited ? 8 : 1),
        ])
        var event: [JSON] = [.string(verb), item]
        switch verb {
        case "revert": event[1] = among(\.item.isEdited)
        case "unfavorite": event[1] = among(\.item.isFavorite)
        case "pick": event[1] = among { $0.item.burst != nil && !$0.item.isBurstPick }
        case "unpick": event[1] = among(\.item.isBurstPick)
        case "unhide": event[1] = among(\.isHidden)
        case "select": event[1] = among { !$0.isSelected }
        case "set_date":
            let dates = entries.values.compactMap(\.item.capturedAt).sorted().map(Self.second)
            event.append(.number(any(of: chance(70) && !dates.isEmpty ? dates : [0, 1, 2, 3])))
        case "add": event[1] = .object(newItem(entries))
        default: break
        }
        guard !["select", "deselect"].contains(verb), chance(isUnderReview ? 70 : 40) else { return event }
        late += 1
        return event + ["late"]
    }

    /// A photo like one that is there, or an item whose name says that it is a copy of one.
    private mutating func newItem(_ entries: [ItemID: FakeLibrary.Entry]) -> Fields {
        added += 1
        let id = chance(3) ? "a" : "x\(added)"
        guard let other = entries.keys.sorted().randomElement(using: &random), let item = entries[other]?.item,
            let date = item.capturedAt.map(Self.second), chance(80)
        else { return ["id": .string(id), "kind": chance(50) ? "video" : "photo", "time": 100] }
        if let name = item.fileName, chance(50) { return copy(id, of: name, at: date, look: 0) }
        return ["id": .string(id), "time": .number(date), "look": any(of: [0, 1, 2])]
    }

    private static func second(_ date: Date) -> Double { date.timeIntervalSinceReferenceDate - 750_000_000 }

    // MARK: Chance

    private mutating func chance(_ percent: Int) -> Bool { Int.random(in: 0..<100, using: &random) < percent }

    private mutating func any<Choice>(of choices: [Choice]) -> Choice { choices.randomElement(using: &random)! }

    /// One of these, each as likely as its weight says.
    private mutating func pick<Choice>(_ choices: [(Choice, Int)]) -> Choice {
        var left = Int.random(in: 0..<choices.reduce(0) { $0 + $1.1 }, using: &random)
        return choices.first {
            left -= $0.1
            return left < 0
        }!.0
    }
}

/// The same numbers for the same seed.
private struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
