import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

/// Swift Testing has a type of this name too.
typealias Confirmation = LookTwiceCore.Confirmation

// MARK: - Launching

/// From the launch on, the library keeps its notices back. The queue hears of a change when a test delivers it,
/// and until then the notice is late.
extension QueueBench {
    /// Launches a queue on a library that holds these photos, a second apart.
    func launch(photos: [ItemID], gates: Gates = .open, rules: ContractRules = ContractRules()) async throws
        -> DeleteQueue
    {
        add(photos)
        return try await launch(gates: gates, rules: rules)
    }

    /// Launches a queue on a library that holds these photos as one group, best first.
    func launch(group: [ItemID], gates: Gates = .open, rules: ContractRules = ContractRules()) async throws
        -> DeleteQueue
    {
        add(group)
        let queue = try await launch(gates: gates, rules: rules)
        await queue.update(groups: [.of(group)])
        return queue
    }

    /// Launches the queue and the copy maker with an original and a copy of it that passed both checks.
    func launchWithCopy(
        of original: LibraryItem = .video("video"), as kind: CopyKind = .video1080,
        rules: ContractRules = ContractRules()
    ) async throws -> (queue: DeleteQueue, maker: CopyMaker, copy: ItemID) {
        library.add(original, content: .file)
        let (queue, maker, _) = try await launchWithCopies(rules: rules)
        let record = try await maker.make(kind, of: original.id)
        try #require(record.check == .passed)
        library.holdNotices()
        return (queue, maker, try #require(record.pairedCopy))
    }

    private func add(_ photos: [ItemID]) {
        for (second, id) in photos.enumerated() where library[id] == nil {
            library.add(.photo(id, at: Double(second)))
        }
        library.holdNotices()
    }
}

extension EngineBench {
    /// Launches the app on a library that holds these items.
    func launch(holding items: [LibraryItem]) async throws -> ReviewEngine {
        for item in items { library.add(item, content: .file) }
        library.holdNotices()
        return try await launch()
    }

    /// What the user has still to be told, as it is on disk.
    var notices: [Notice] {
        get throws { try store.appState()?.notices ?? [] }
    }

    /// Makes these photos look the same, best first. A test that gives the queue such a group by hand gets the same
    /// one from the analysis.
    func lookAlike(_ photos: [ItemID]) {
        for (rank, id) in photos.enumerated() {
            analyzer.set(look: 0, for: id)
            analyzer.set(ImageScores(aesthetics: 1 - Double(rank) / 10), for: id)
        }
    }
}

extension ReviewEngine {
    /// Copies these videos, queues each as replaced by its copy, and deletes them in one batch.
    func sendReplaced(_ videos: ItemID...) async throws {
        for id in videos {
            let copy = try #require(try await copies.make(.video1080, of: id).pairedCopy)
            try await queue.deleteOriginal(replacedBy: copy)
        }
        await queue.sendEverything()
        try #require(queue.updates.value.decisions.isEmpty)
    }

    /// What the Copy screen lists.
    nonisolated func copyList(_ bench: EngineBench) throws -> [CopyListEntry] {
        CopyListEntry.all(
            rows: index.state.value.rows, records: try CopyJournal(bench.copyStorage).records,
            pairs: queue.updates.value.pairs)
    }
}

extension Locks {
    /// Every gate is open, and there is no attempt and no copy job.
    static var open: Locks {
        var locks = Locks()
        locks.allowsRAW = true
        locks.allowsBursts = true
        return locks
    }
}

extension Data {
    /// A file long enough for a smaller copy to save something.
    static let file = Data(repeating: 7, count: 1000)
}

extension LibraryItem {
    static func live(_ id: ItemID, at seconds: Double = 0) -> LibraryItem {
        var item = photo(id, at: seconds)
        item.traits = [.live, .hdr, .depth]
        item.files.append(LibraryFile(role: .pairedVideo, name: "\(id).MOV", type: "com.apple.quicktime-movie"))
        return item
    }

    static func raw(_ id: ItemID, at seconds: Double = 0) -> LibraryItem {
        var item = photo(id, at: seconds)
        item.files.append(
            LibraryFile(role: .alternatePhoto, name: "\(id).DNG", type: "com.adobe.raw-image", isRAW: true))
        return item
    }

    static func burst(_ id: ItemID, at seconds: Double = 0, isPicked: Bool = false) -> LibraryItem {
        var item = photo(id, at: seconds)
        item.burst = "burst"
        item.isBurstPick = isPicked
        return item
    }
}

// MARK: - What happens in Photos

/// Something that happens to one item in Photos.
enum Change: CaseIterable, Sendable {
    case removed, hidden, deselected
    case edited, reverted
    case favorited, unfavorited, dated, captioned

    /// The app cannot tell these three apart.
    static let outOfView: [Change] = [.removed, .hidden, .deselected]
    static let content: [Change] = [.edited, .reverted]
    /// While the app runs, Photos says that these are no edits.
    static let metadata: [Change] = [.favorited, .unfavorited, .dated, .captioned]

    /// Makes room for the change before the launch: there is an edit to revert, or a mark to take off.
    func prepare(_ id: ItemID, in library: FakeLibrary) {
        switch self {
        case .deselected: library.setAccess(.limited)
        case .reverted: library.edit(id)
        case .unfavorited: library.setFavorite(true, id)
        default: break
        }
    }

    func happen(to id: ItemID, in library: FakeLibrary) {
        switch self {
        case .removed: library.remove([id])
        case .hidden: library.setHidden(true, id)
        case .deselected: library.setSelected(false, id)
        case .edited: library.edit(id)
        case .reverted: library.revert(id)
        case .favorited: library.setFavorite(true, id)
        case .unfavorited: library.setFavorite(false, id)
        case .dated: library.setDate(library[id]?.item.capturedAt?.addingTimeInterval(-3600), id)
        case .captioned: library.touch(id)
        }
    }
}

/// When a change comes on the way from a decision to Confirm, and whether the app has heard of it by then.
enum Moment: CaseIterable, Sendable {
    case beforeReview, beforeReviewUnseen, duringReview, duringReviewUnseen

    var isSeen: Bool { self == .beforeReview || self == .duringReview }
    var isDuringReview: Bool { self == .duringReview || self == .duringReviewUnseen }

    /// What Confirm says when the change stops the delete: no list opened, the open one was void at once, or
    /// the recheck found it.
    func refusal(_ fault: RecheckFault) -> SendRefusal? {
        switch self {
        case .beforeReview, .beforeReviewUnseen: nil
        case .duringReview: .noOpenReview
        case .duringReviewUnseen: .changed(fault)
        }
    }
}

// MARK: - Asking the queue

extension DeleteQueue {
    nonisolated subscript(id: ItemID) -> Decision? { updates.value.decisions[id] }

    /// Hands over the notices the fake library has kept back.
    func deliver(_ library: FakeLibrary, for item: ItemID? = nil) {
        for notice in library.takeNotices(for: item) { libraryChanged(notice) }
    }

    /// Opens the final review of these items. A test that needs a list ends here without one.
    func review(_ items: ItemID...) throws -> Snapshot { try #require(openReview(of: items).list) }

    /// Opens the final review and confirms the list it shows.
    /// - Returns: nil when no list opened.
    @discardableResult
    func send(_ items: ItemID...) async -> Confirmation? {
        guard let list = openReview(of: items).list else { return nil }
        return await confirm(list.id)
    }

    /// The user opens the final review on everything in the queue and confirms it.
    func sendEverything() async {
        if let list = openReview(of: updates.value.active.map(\.item)).list { _ = await confirm(list.id) }
    }

    /// Sends these items, and the app is killed under the prompt, so no answer ever reaches it.
    /// - Parameter removing: whether Photos deletes them all the same.
    func sendAndDie(_ items: ItemID..., removing: Bool, _ library: FakeLibrary) async throws {
        library.onPrompt { _ in .noAnswer(removing: removing) }
        let list = try #require(openReview(of: items).list)
        Task { await confirm(list.id) }
        try #require(
            await eventually {
                library.requests.last == items && !(removing && library.entries.keys.contains(where: items.contains))
            })
        library.onPrompt { _ in .delete }
    }

    /// The same, while something happens on the way.
    func send(_ item: ItemID, _ moment: Moment, _ library: FakeLibrary, _ event: @Sendable () -> Void) async throws
        -> Confirmation?
    {
        let open = moment.isDuringReview ? try review(item) : nil
        event()
        if moment.isSeen { deliver(library) }
        guard let list = open ?? openReview(of: [item]).list else { return nil }
        return await confirm(list.id)
    }
}

extension ReviewOpening {
    var list: Snapshot? { if case .opened(let list, _) = self { list } else { nil } }
    var held: [ItemID: HoldReason] {
        switch self {
        case .opened(_, let held), .refused(_, let held): held
        }
    }
    var refusal: ReviewRefusal? { if case .refused(let refusal, _) = self { refusal } else { nil } }
}

extension Confirmation {
    var summary: AttemptSummary? { if case .answered(let summary, _) = self { summary } else { nil } }
    var refusal: SendRefusal? { if case .notSent(let refusal) = self { refusal } else { nil } }
}

/// The iOS prompt, up until a test answers it.
struct HeldPrompt {
    private let isUp = Broadcast(false)
    private let choices = AsyncStream.makeStream(of: PromptChoice.self)

    init(_ library: FakeLibrary) {
        library.onPrompt { [isUp, choices] _ in
            isUp.send(true)
            return await choices.stream.first { _ in true } ?? .dontAllow
        }
    }

    func appears() async throws { try #require(await eventually { isUp.value }) }
    func answer(_ choice: PromptChoice) { choices.continuation.yield(choice) }
}

// MARK: - Looking from outside

extension FakeLibrary {
    /// Changes an item in a way that Photos has no action for.
    func alter(_ id: ItemID, _ change: (inout Entry) -> Void) {
        guard var entry = self[id] else { return }
        change(&entry)
        entry.item.modifiedAt = nil
        add(entry.item, content: entry.content, placement: entry.placement)
    }

    /// Whether every one of these is still in the library, in view or not.
    func keeps(_ ids: ItemID...) -> Bool { ids.allSatisfy { self[$0] != nil } }
}

/// A disk with room for one more line in a journal, and none to write it anew.
struct NearlyFull: JournalStorage {
    let storage: MemoryJournal
    func read() throws -> [Data] { try storage.read() }
    func append(_ entry: Data) throws { try storage.append(entry) }
    func replace(with entries: [Data]) throws { throw CocoaError(.fileWriteOutOfSpace) }
}

extension MemoryJournal {
    /// Whether an item's identifier is anywhere in the bytes on disk.
    func names(_ id: ItemID) -> Bool { entries.contains { String(decoding: $0, as: UTF8.self).contains("\"\(id)\"") } }
}
