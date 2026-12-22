import DriverKit
import Foundation
import LookTwiceCore
import LookTwiceFake

/// What a step can do wrong. Each text starts with the rule it breaks.
enum Fault: String, CaseIterable, Comparable, Sendable {
    case sentUnconfirmed = "S1: the request was not the list the user confirmed"
    case sentUndecided = "S1: a photo was sent whose decision was gone or needed another look"
    case sentGone = "S2: a photo was sent that was out of view"
    case sentChanged = "S2: a photo was sent that had changed since the final review"
    case sentEdited = "S2: a photo was sent that had been edited since it was decided"
    case sentTwice = "S3: a list was sent twice"
    case keeperGone = "S4: a group decision was sent without its keeper in view"
    case keeperQueued = "S4: a group decision was sent with its keeper queued"
    case keeperEdited = "S4: a group decision was sent after its keeper had been edited"
    case keeperIsCopy = "S4: a group decision was sent whose keeper is a copy of the photo"
    case groupEmptied = "S4: a request held every photo of a group"
    case nobodyHeldBack = "S4: every photo of a group was queued and none held back"
    case keeperSent = "S4: a keeper was sent with every photo of its group queued"
    case keeperQueuedToo = "S4: a keeper was queued and a decision that rests on it still stood"
    case sentLocked = "S5: a locked photo was sent"
    case sentProtected = "S5: a protected photo was sent without an override"
    case sentProtectedAgain = "S5: a photo was sent on an override from before its protection went and came back"
    case queuedLocked = "S5: a locked photo was queued"
    case queuedProtected = "S5: a protected photo was queued without an override"
    case sentWhileOpen = "S6: a request was sent while an earlier one was open"
    case openUnlocked = "S6: a photo of the open request was not locked"
    case closedEarly = "S6: a request counted as closed that nothing had closed"
    case copyGone = "S7: an original was sent without its copy in view"
    case copyQueued = "S7: an original was sent with its copy queued"
    case copyNotIntact = "S7: an original was sent whose copy was not intact"
    case pairSent = "S7: a request held a copy and its original"
    case tieLost = "S7: an original decided on again no longer rested on its copy"
    case jobChangedLibrary = "C1: a copy job did more to the library than add one item"
    case jobQueued = "C1: a copy job queued an item"
    case savedUnjournaled = "C2: a copy was saved that the journal had not taken"
    case savedUnknown = "C2: a copy saved before a kill was not on record afterwards"
    case jobQueuedItsCopy = "C3: a copy job queued the copy it had saved"
    case offeredUnfit = "C4: a copy counted as a replacement that had not passed its checks"
    case offeredChanged = "C4: a copy counted as a replacement after it or its original had changed"
    case pairQueued = "C5: a copy and its original both held a decision"
    case pairGrouped = "C5: a copy and its original were in one group"
    case otherHalfUnlocked = "C5: the other half of a photo in an open request was not locked"
    case jobBelowFullAccess = "C6: a copy job ran without full access"
    case twoJobs = "C6: two copy jobs ran at once"
    case unnamed = "C7: a copy was saved under a name that does not tell its original"
    case pairUnknown = "C7: the app did not pair a copy with its original"
    // What every rule takes for granted.
    case falseReport = "a request was reported otherwise than it ended"
    case nobodyDecided = "a decision was there that the user had not made"
    case lossUnsaid = "a decision needed another look and did not say that its keeper or copy had gone"
    case libraryChanged = "the library changed without a request, a job or an event in Photos"

    /// nil when it breaks no single rule.
    var rule: ContractRule? { ContractRule(rawValue: String(rawValue.prefix(2))) }
    static func < (a: Fault, b: Fault) -> Bool { a.rawValue < b.rawValue }
}

/// Watches a run from outside and says where it breaks the contracts.
///
/// It is given the trace and the library, and never the queue. What was edited, what was decided and which pairs
/// there are, it writes down for itself, as plainly as the contracts put it.
struct Judge {
    private let gates: Gates
    private var library: Library
    private var step: Step
    /// The number of the step. Everything below is dated with it.
    private var now = 0
    private var faults: Set<Fault> = []

    /// When each item was last edited. A change the app could not classify counts as an edit.
    private var edits: [ItemID: Int] = [:]
    /// When each item last changed in another way, for changes whose notice is held back.
    private var untold: [ItemID: Int] = [:]
    /// The items with a notice held back.
    private var late: Set<ItemID> = []

    /// The decisions, also while the app is killed.
    private var decisions: [ItemID: Step.Decision] = [:]
    private var decidedAt: [ItemID: Int] = [:]
    /// The protections the user overrode for a decision, as long as they have applied ever since.
    private var overridden: [ItemID: Set<Protection>] = [:]
    /// The overridden protections that went while the app was not told.
    private var lapsed: [ItemID: Set<Protection>] = [:]

    /// The final review the user can confirm, with its items as they were.
    private var list: (items: [LibraryItem], isSent: Bool)?
    /// The request whose outcome is not recorded.
    private var open: Request?
    /// The requests iOS still holds, oldest first.
    private var asked: [Request] = []
    private var requests = 0

    private var copies: [ItemID: Copy] = [:]
    private var job: (original: ItemID, began: Int)?
    /// A copy saved by a job that was killed right after it.
    private var unsettled: ItemID?

    private struct Request {
        var items: [ItemID]
        let sentAt: Int
        /// How many of its photos the app could not find when it closed it without an answer. The user knows of those.
        var saidMissing: Int?
    }

    /// A copy that a job saved or that was checked again.
    private struct Copy {
        let original: ItemID
        /// When the job began, or when it was checked again.
        let began: Int
        /// What its file held then.
        let content: Data
        var hasPassed = false
        /// Both halves have been in view ever since. If not, the app may know the pair by its name alone.
        var isOnRecord = true
    }

    private struct Pair: Hashable {
        let copy, original: ItemID
        var halves: [ItemID] { [copy, original] }
    }

    init(_ scenario: Scenario, _ first: Step, in fake: FakeLibrary) {
        gates = scenario.gates
        library = Library(fake)
        step = first
    }

    /// Judges the step that has just been played.
    mutating func judge(_ step: Step, in fake: FakeLibrary) -> Set<Fault> {
        let before = (step: self.step, library: library)
        (self.step, library) = (step, Library(fake))
        now += 1
        faults = []

        let event = Event(step.event ?? [])
        followLibrary(event, before.library)
        for request in fake.requests.dropFirst(requests) { judgeRequest(request, before.step.app?.groups ?? []) }
        requests = fake.requests.count
        followRequests(event)
        let new = Set(library.entries.keys).subtracting(before.library.entries.keys)
        followCopies(event, new)
        followDecisions(event, new, before.step.app?.groups ?? [])
        if let app = step.app { judgeState(app) }
        // Opening another review, leaving it or losing the app takes the list away.
        if ["freeze", "close_review"].contains(event.verb) || step.app == nil { list = nil }
        if event.verb == "freeze", let listed = step.app?.list { list = (listed.compactMap { library[$0] }, false) }
        return faults
    }

    private mutating func expect(_ holds: Bool, _ fault: Fault) { if !holds { faults.insert(fault) } }

    // MARK: The library

    private mutating func followLibrary(_ event: Event, _ before: Library) {
        let gone = Set(before.entries.keys).subtracting(library.entries.keys)
        let new = Set(library.entries.keys).subtracting(before.entries.keys)
        let changed = library.entries.contains { id, entry in before.entries[id].map { $0 != entry } ?? false }
        switch event.verb {
        case _ where Event.inPhotos.contains(event.verb): break
        case _ where Event.jobs.contains(event.verb):
            expect(gone.isEmpty && !changed && new.count <= 1, .jobChangedLibrary)
        case "prompt" where event.has("success"):
            expect(gone.isSubset(of: asked.first?.items ?? []) && new.isEmpty && !changed, .libraryChanged)
        default:
            expect(gone.isEmpty && new.isEmpty && !changed, .libraryChanged)
        }

        if event.has("late"), !step.isRefused, let item = event.item { late.insert(item) }
        if event.verb == "deliver" {
            late = event.item.map { late.subtracting([$0]) } ?? []
            untold = untold.filter { late.contains($0.key) }
        }
        for (id, entry) in library.entries {
            guard let earlier = before.entries[id]?.item else {
                edits[id] = now
                continue
            }
            let item = entry.item
            if item.isEdited != earlier.isEdited || item.contentChangedAt != earlier.contentChangedAt {
                edits[id] = now
            } else if item.modifiedAt != earlier.modifiedAt {
                untold[id] = late.contains(id) && event.has("late") ? now : nil
                // Nobody was there to be told what kind of change it was.
                if step.app == nil { edits[id] = now }
            }
        }
        // A kill drops the notices held back, so the app finds those changes without a word about their kind.
        if step.app == nil {
            edits.merge(untold, uniquingKeysWith: max)
            (untold, late) = ([:], [])
        }
    }

    private func isEdited(_ item: ItemID, since time: Int) -> Bool { edits[item].map { $0 > time } ?? false }

    /// Every pair in view: those a job made or Check again confirmed, and those that file names and dates tell.
    private var pairs: Set<Pair> {
        var pairs = Set(copies.filter(\.value.isOnRecord).map { Pair(copy: $0.key, original: $0.value.original) })
        for copy in library.entries.keys {
            for original in library.originals(namedBy: copy) { pairs.insert(Pair(copy: copy, original: original)) }
        }
        return pairs.filter { $0.halves.allSatisfy { library[$0] != nil } }
    }

    // MARK: Requests

    /// - Parameter groups: as they were when the user confirmed.
    private mutating func judgeRequest(_ sent: [ItemID], _ groups: [Step.Group]) {
        let batch = Set(sent), pairs = pairs
        expect(open == nil, .sentWhileOpen)
        expect(list.map { $0.items.map(\.id) == sent } ?? false, .sentUnconfirmed)
        expect(list?.isSent != true, .sentTwice)
        list?.isSent = true

        for id in sent {
            guard let item = library[id] else {
                expect(false, .sentGone)
                continue
            }
            if let frozen = list?.items.first(where: { $0.id == id }) { expect(frozen == item, .sentChanged) }
            guard let decision = decisions[id], decision.stale == nil, let time = decidedAt[id] else {
                expect(false, .sentUndecided)
                continue
            }
            expect(!isEdited(id, since: time), .sentEdited)
            expect(!isLocked(item, pairs), .sentLocked)
            let asked = item.protections.subtracting(overridden[id] ?? [])
            expect(asked.isEmpty, asked.isSubset(of: lapsed[id] ?? []) ? .sentProtectedAgain : .sentProtected)

            guard let support = decision.restsOn else { continue }
            let isThere = library[support] != nil, isQueued = decisions[support] != nil || batch.contains(support)
            if decision.isGroupDecision {
                expect(isThere, .keeperGone)
                expect(!isQueued, .keeperQueued)
                expect(!isEdited(support, since: time), .keeperEdited)
                expect(!pairs.contains(Pair(copy: support, original: id)), .keeperIsCopy)
            } else {
                expect(isThere, .copyGone)
                expect(!isQueued, .copyQueued)
                expect(isIntact(support, for: id), .copyNotIntact)
            }
        }
        for group in groups {
            let members = group.members.filter { library[$0] != nil }
            expect(members.count < 2 || !batch.isSuperset(of: members), .groupEmptied)
            let areAllQueued = members.count > 1 && members.allSatisfy { decisions[$0] != nil }
            expect(!areAllQueued || !batch.contains(group.keeper), .keeperSent)
        }
        for pair in pairs { expect(!batch.isSuperset(of: pair.halves), .pairSent) }

        let request = Request(items: sent, sentAt: now)
        open = request
        asked.append(request)
    }

    /// Follows the answers, and what the app says came of a request.
    private mutating func followRequests(_ event: Event) {
        var answered: Request?
        if event.verb == "prompt", !step.isRefused { answered = asked.removeFirst() }
        if event.verb == "replace_ids" {
            for index in asked.indices { asked[index].items = asked[index].items.map { ItemID($0.rawValue + "'") } }
        }
        guard let app = step.app else {
            asked = []
            return
        }
        if let answered, answered.sentAt != open?.sentAt {
            judgeLateAnswer(to: answered, event, app.report)
        } else if let report = app.report {
            let isAnswer = answered != nil && !event.has("never")
            // Without a history, a library that shows nothing the app knows counts as another one.
            let others = ["launch", "access", "replace_ids", "lose_history"]
            expect(open != nil && (isAnswer || others.contains(event.verb)), .closedEarly)
            // Only a success answer says that a photo was deleted. Otherwise a missing one is just missing.
            let missing = open?.items.count { library[$0] == nil } ?? 0
            let isRemoved = isAnswer && event.has("success")
            let counts = (report.removed, report.notCheckable, report.present)
            expect(
                (report.outcome == .removed) == isRemoved
                    && counts == (isRemoved ? missing : 0, isRemoved ? 0 : missing, (open?.items.count ?? 0) - missing),
                .falseReport)
            if let index = asked.firstIndex(where: { $0.sentAt == open?.sentAt }) {
                asked[index].saidMissing = missing
            }
            open = nil
        }
        // Everything noted about the old library is erased, and with it what was said about a request.
        if app.notices.contains(.libraryReplaced) {
            for index in asked.indices { asked[index].saidMissing = nil }
        }
        expect(Set(app.unresolved ?? []) == Set(open?.items ?? []), .closedEarly)
    }

    /// Photos answers a request the app has closed by now. The user hears of it only if more of its photos are gone
    /// than they were told.
    private mutating func judgeLateAnswer(to request: Request, _ event: Event, _ report: Step.Report?) {
        let missing = request.items.count { library[$0] == nil }
        guard event.has("success"), let said = request.saidMissing, missing > said else {
            return expect(report == nil, .falseReport)
        }
        let counts = report.map { ($0.removed, $0.notCheckable, $0.present) }
        expect(counts.map { $0 == (0, missing, request.items.count - missing) } ?? false, .falseReport)
    }

    // MARK: Copies

    private mutating func followCopies(_ event: Event, _ new: Set<ItemID>) {
        let isJob = Event.jobs.contains(event.verb), began = event.verb == "copy_end" ? job?.began : now
        let original = event.verb == "copy_end" ? job?.original : event.item
        if isJob, event.verb != "copy_end", !step.isRefused {
            expect(library.access == .full, .jobBelowFullAccess)
            expect(job == nil, .twoJobs)
        }
        if event.verb == "copy_unjournaled" { expect(new.isEmpty, .savedUnjournaled) }
        if isJob, let began, let original, let id = new.first, let saved = library.entries[id] {
            copies[id] = Copy(original: original, began: began, content: saved.content)
            if let original = library.entries[original]?.item {
                let name = CopyFileName(saved.item.fileName)
                expect(
                    name?.original == original.fileName && (name?.isOfEdited == true || !original.isEdited), .unnamed)
            }
            if event.verb == "copy_killed" { unsettled = id }
        }
        if event.verb == "check_again", !step.isRefused, let id = event.item, let copy = library.entries[id],
            let original = library.originals(namedBy: id).first
        {
            copies[id] = Copy(original: original, began: now, content: copy.content)
        }
        for (id, copy) in copies where library[id] == nil || library[copy.original] == nil {
            copies[id]?.isOnRecord = false
        }
        if event.verb == "copy_begin", !step.isRefused { job = event.item.map { ($0, now) } }

        guard let app = step.app else {
            job = nil
            return
        }
        if app.job == nil { job = nil } else { expect(library.access == .full, .jobBelowFullAccess) }
        if event.verb == "launch", let id = unsettled {
            unsettled = nil
            // Below full access a copy cannot be checked, and its record goes.
            if library.access != .full {
                copies[id]?.isOnRecord = false
            } else if copies[id]?.isOnRecord == true {
                expect(![nil, .notChecked, .unfinished].contains(app.copies[id]?.standing), .savedUnknown)
            }
        }
    }

    /// The app takes this copy for a replacement.
    private mutating func judgeOffer(_ copy: ItemID, for original: ItemID?) {
        let hasPassed = copies[copy]?.hasPassed == true && copies[copy]?.original == original
        expect(hasPassed, .offeredUnfit)
        expect(!hasPassed || isIntact(copy, for: original), .offeredChanged)
    }

    /// Whether a copy passed both checks and neither it nor its original has changed since.
    private func isIntact(_ copy: ItemID, for original: ItemID?) -> Bool {
        guard let record = copies[copy], record.hasPassed, record.original == original,
            let entry = library.entries[copy]
        else { return false }
        return entry.content == record.content && !entry.item.isEdited
            && !isEdited(record.original, since: record.began)
    }

    /// Whether a copy has what the checks ask for.
    private func isFit(_ copy: ItemID, for original: ItemID) -> Bool {
        guard let copy = library.entries[copy], let original = library.entries[original] else { return false }
        return copy.item.isFavorite == original.item.isFavorite && copy.item.isSameMoment(as: original.item)
            && CopyFileName(copy.item.fileName)?.original == original.item.fileName
            && (copy.item.media == .photo
                ? copy.content == original.content : copy.content.count < original.content.count)
    }

    // MARK: Decisions

    /// - Parameter groups: as they were when the user acted.
    private mutating func followDecisions(_ event: Event, _ new: Set<ItemID>, _ groups: [Step.Group]) {
        for (id, protections) in overridden {
            let left = protections.intersection(library.entries[id]?.item.protections ?? [])
            if event.has("late") { lapsed[id, default: []].formUnion(protections.subtracting(left)) }
            overridden[id] = left
        }
        guard let app = step.app else { return }

        // What this event says the user decided.
        var chosen: Set<ItemID> = []
        if !step.isRefused, let item = event.item {
            switch event.verb {
            case "delete": chosen = [item]
            case "queue_others":
                chosen = Set(groups.first { $0.members.contains(item) }?.members ?? [])
                    .filter { app.decisions[$0]?.isGroupDecision == true }
            case "queue_original":
                chosen = Set(app.decisions.filter { !$0.value.isGroupDecision && $0.value.restsOn == item }.keys)
                judgeOffer(item, for: chosen.first ?? copies[item]?.original)
            default: break
            }
        }
        let pairs = pairs
        for (id, decision) in app.decisions {
            let earlier = decisions[id]
            let isNew = earlier.map {
                decision.stale == nil && ($0.stale != nil || $0.restsOn != decision.restsOn
                    || $0.isGroupDecision != decision.isGroupDecision)
            } ?? true
            guard chosen.contains(id) else {
                if isNew {
                    let isJob = Event.jobs.contains(event.verb)
                    expect(false, !isJob ? .nobodyDecided : new.contains(id) ? .jobQueuedItsCopy : .jobQueued)
                }
                continue
            }
            decidedAt[id] = now
            if event.verb == "delete", let earlier, !earlier.isGroupDecision, let copy = earlier.restsOn,
                app.copies[copy]?.standing == .replacement
            {
                expect(decision.restsOn == copy, .tieLost)
            }
            guard let item = library[id] else { continue }
            if event.has("override") { overridden[id] = item.protections }
            guard isNew else { continue }
            lapsed[id] = nil
            if decision.isGroupDecision { overridden[id] = [] }
            expect(!isLocked(item, pairs), .queuedLocked)
            expect(item.protections.isSubset(of: overridden[id] ?? []), .queuedProtected)
            for pair in pairs where pair.halves.contains(id) {
                expect(pair.halves.contains { app.decisions[$0] == nil }, .pairQueued)
            }
        }
        decisions = app.decisions
        decidedAt = decidedAt.filter { decisions[$0.key] != nil }
        overridden = overridden.filter { decisions[$0.key] != nil }
    }

    private func isLocked(_ item: LibraryItem, _ pairs: Set<Pair>) -> Bool {
        if item.isRAW && !gates.rawQueueing || item.burst != nil && !gates.burstQueueing { return true }
        if job?.original == item.id { return true }
        let inFlight = Set(open?.items ?? [])
        return inFlight.contains(item.id)
            || pairs.contains { $0.halves.contains(item.id) && !inFlight.isDisjoint(with: $0.halves) }
    }

    // MARK: What the app shows

    private mutating func judgeState(_ app: Step.App) {
        let queued = Set(app.decisions.keys), inFlight = Set(open?.items ?? [])
        for id in inFlight where library[id] != nil {
            expect(app.locked[id]?.contains(.unresolvedAttempt) == true, .openUnlocked)
        }
        for decision in app.decisions.values where decision.isGroupDecision && decision.stale == nil {
            expect(decision.restsOn.map { !queued.contains($0) } ?? false, .keeperQueuedToo)
        }
        for (id, copy) in app.copies where copy.standing == .replacement {
            if let record = copies[id], !record.hasPassed {
                expect(isFit(id, for: record.original), .offeredUnfit)
                copies[id]?.hasPassed = true
            }
            judgeOffer(id, for: copies[id]?.original)
        }

        // The app cannot know what it has not been told.
        guard late.isEmpty else { return }
        for decision in app.decisions.values {
            guard let support = decision.restsOn, library[support] == nil else { continue }
            expect([.keeperUnavailable, .copyUnavailable].contains(decision.stale), .lossUnsaid)
        }
        for group in app.groups {
            let members = group.members.filter { library[$0] != nil }
            let areAllQueued = members.allSatisfy { app.decisions[$0].map { $0.stale == nil } ?? false }
            expect(members.count < 2 || !areAllQueued, .nobodyHeldBack)
        }
        for pair in pairs {
            let isPaired = app.copies[pair.copy]?.originals.contains(pair.original) == true
            let isGrouped = app.groups.contains { Set($0.members).isSuperset(of: pair.halves) }
            expect(isPaired, .pairUnknown)
            expect(!isGrouped, .pairGrouped)
            guard isPaired else { continue }
            expect(!queued.isSuperset(of: pair.halves), .pairQueued)
            for (half, other) in [(pair.copy, pair.original), (pair.original, pair.copy)]
            where inFlight.contains(half) && !inFlight.contains(other) {
                expect(app.locked[other]?.contains(.otherHalfUnresolved) == true, .otherHalfUnlocked)
            }
        }
    }
}

// MARK: - What the judge sees

/// An event of the script, taken apart.
private struct Event {
    let verb: String
    /// The item it is about. In an answer to iOS this is the answer.
    let item: ItemID?
    private let words: Set<String>

    init(_ event: [JSON]) {
        verb = event.first?.text ?? ""
        words = Set(event.dropFirst().compactMap(\.text))
        item = event.dropFirst().first.flatMap { $0.text ?? $0["id"]?.text }.map { ItemID($0) }
    }

    func has(_ word: String) -> Bool { words.contains(word) }

    static let jobs: Set<String> = [
        "copy", "copy_begin", "copy_end", "copy_killed", "copy_unjournaled", "copy_lossy",
    ]
    static let inPhotos: Set<String> = [
        "edit", "revert", "favorite", "unfavorite", "pick", "unpick", "set_date", "touch", "rewrite", "remove", "hide",
        "unhide", "add", "select", "deselect", "access", "replace_ids",
    ]
}

/// What the library holds at one moment.
private struct Library {
    let entries: [ItemID: FakeLibrary.Entry]
    let access: PhotosAccess

    init(_ fake: FakeLibrary) { (entries, access) = (fake.entries, fake.access()) }

    /// The item, if the app can fetch it.
    subscript(id: ItemID) -> LibraryItem? {
        guard let entry = entries[id], !entry.isHidden, access == .full || access == .limited && entry.isSelected
        else { return nil }
        return entry.item
    }

    /// The items in view that the file name of a copy names, if they were taken in the same second.
    func originals(namedBy copy: ItemID) -> [ItemID] {
        guard let copy = self[copy], let name = CopyFileName(copy.fileName) else { return [] }
        return entries.keys.filter { id in
            guard id != copy.id, let item = self[id] else { return false }
            return item.fileName == name.original && item.isSameMoment(as: copy)
        }
    }
}

/// The file name of a copy, read without the app's own reader.
private struct CopyFileName {
    let original: String
    let isOfEdited: Bool

    init?(_ name: String?) {
        guard let name, let dot = name.lastIndex(of: "."),
            let marker = ["looktwice-copy--", "looktwice-copy-edited--"].first(where: name.hasPrefix)
        else { return nil }
        original = String(name[..<dot].dropFirst(marker.count))
        isOfEdited = marker == "looktwice-copy-edited--"
    }
}

extension LibraryItem {
    fileprivate func isSameMoment(as other: LibraryItem) -> Bool {
        guard let mine = capturedAt, let theirs = other.capturedAt else { return capturedAt == other.capturedAt }
        return abs(mine.timeIntervalSince(theirs)) < 1
    }

    fileprivate var protections: Set<Protection> {
        let all: [(Bool, Protection)] = [
            (isFavorite, .favorite), (isEdited, .edited), (isRAW, .raw), (isBurstPick, .burstPick),
        ]
        return Set(all.filter(\.0).map(\.1))
    }
}
