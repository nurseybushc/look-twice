import LookTwiceCore
import SwiftUI

/// The copies the user has asked for in this session. Core makes one at a time, so the rest wait here, in
/// memory only: quitting drops them, and nothing half done is left behind.
@Observable
final class CopyRunner {
    struct Job: Identifiable, Hashable {
        let item: ItemID
        let kind: CopyKind
        /// The user has agreed that the copy makes this video's edits permanent.
        let isOverriding: Bool

        /// An item waits for one copy at most.
        var id: ItemID { item }
    }

    /// A job that never began, so the copy journal does not know it.
    struct Refused: Identifiable {
        let job: Job
        let reason: CopyRefusal
        var id: ItemID { job.id }
    }

    /// It is set a moment before the first progress comes in, and as long as anything is being made.
    private(set) var current: Job?
    private(set) var waiting: [Job] = []
    private(set) var refused: [Refused] = []
    /// Jobs that are over, each with its record, until the list of copies says what came of them. The list is a moment
    /// behind, and in between their items would pass for some without a copy.
    private(set) var over: [(record: UUID, job: Job)] = []
    /// How far the last job came. nil before its first progress.
    private(set) var step: CopyProgress.Step?
    /// The user has stopped the last job.
    private(set) var isCancelling = false
    /// The copies that Check again is reading. That goes on while the user is on another screen.
    private(set) var checking: Set<ItemID> = []
    /// Why the last check of a copy could not be made, while the list still offers another one.
    private(set) var checkRefusals: [CopyListEntry: CheckAgainRefusal] = [:]

    @ObservationIgnored private var making: Task<CopyRecord, any Error>?

    /// Nothing is running, waiting or left to be read.
    var isEmpty: Bool { items.isEmpty && refused.isEmpty }
    /// What is being made, what is not listed yet, and what waits.
    var items: [ItemID] { ([current].compactMap(\.self) + over.map(\.job) + waiting).map(\.item) }
    func holds(_ item: ItemID) -> Bool { items.contains(item) }

    func add(_ jobs: [Job], in session: Session) {
        let items = Set(jobs.map(\.item))
        waiting.removeAll { items.contains($0.item) }
        refused.removeAll { items.contains($0.id) }
        waiting += jobs.filter { $0.item != current?.item }
        if current == nil { startNext(in: session) }
    }

    func takeOut(_ item: ItemID) { waiting.removeAll { $0.item == item } }
    func dismiss(_ item: ItemID) { refused.removeAll { $0.id == item } }

    /// Stops the job that is running. What waits goes on. Once its file is on the way to Photos it finishes.
    func cancel() {
        isCancelling = making != nil
        making?.cancel()
    }

    func stop() {
        waiting = []
        making?.cancel()
    }

    func follow(_ progress: CopyProgress?) {
        // The last one of a job can come in when the next has begun.
        if let progress, progress.original == current?.item { step = progress.step }
    }

    /// Lets go of a job that is over once the list of copies has what came of it. The list never will when the record
    /// is gone, as it is without the original. The reason why a copy could not be checked goes with its entry.
    func handOver(in session: Session) {
        checkRefusals = checkRefusals.filter { session.overview.copies.contains($0.key) }
        guard !over.isEmpty else { return }
        let records = Set(session.engine.copies.records.map(\.id))
        let listed = Set(session.overview.copies.filter { $0.status != .running }.compactMap { $0.record?.id })
        over.removeAll { listed.contains($0.record) || !records.contains($0.record) }
    }

    private func startNext(in session: Session) {
        current = waiting.isEmpty ? nil : waiting.removeFirst()
        guard let job = current else { return }
        step = nil
        isCancelling = false
        let making = Task {
            try await session.engine.copies.make(job.kind, of: job.item, overriding: job.isOverriding)
        }
        self.making = making
        Task {
            do {
                let record = try await making.value
                var lines = record.outcome(await standing(of: record, in: session))
                if isCancelling, record.check != nil { lines.insert("It was too late to cancel.", at: 0) }
                session.say(lines)
                over.append((record.id, job))
            } catch {
                let reason = error as? CopyRefusal ?? .unavailable
                refused.append(Refused(job: job, reason: reason))
                session.say(["No smaller copy was made.", reason.line])
            }
            self.making = nil
            startNext(in: session)
            handOver(in: session)
        }
    }

    /// Reads a copy and its original to the end, which takes a while for a long video.
    func checkAgain(_ entry: CopyListEntry, in session: Session) {
        guard let copy = entry.copy, checking.insert(copy).inserted else { return }
        Task {
            do throws(CheckAgainRefusal) {
                let record = try await session.engine.copies.checkAgain(copy)
                session.say(record.outcome(await standing(of: record, in: session)))
            } catch {
                checkRefusals[entry] = error
                session.say(["A smaller copy could not be checked.", error.line])
            }
            checking.remove(copy)
        }
    }

    /// How a copy stands toward its original now. nil when one of them can't be found.
    private func standing(of record: CopyRecord, in session: Session) async -> CopyStanding? {
        guard let copy = record.copy, let saved = await session.engine.item(copy),
            let original = await session.engine.item(record.original)
        else { return nil }
        return record.standing(original: ItemState(original), copy: ItemState(saved))
    }
}

nonisolated extension CopyRecord {
    /// What came of a job or of Check again, for the moment it ends. The copies screen says more.
    /// - Parameter standing: how the copy stands by then. Photos can touch a new item at once, and one that passed its
    ///   check can't be compared until its file was read again.
    func outcome(_ standing: CopyStanding?) -> [LocalizedStringResource] {
        switch (end, check) {
        // The copy or its original left the library, or access was cut. Photos may have been saving the copy at that
        // moment.
        case (.interrupted, _) where copy != nil, (nil, nil):
            ["The copy could not be checked. If it was saved, you will find it in Photos."]
        case (.cancelled, _): ["Cancelled. Nothing was saved."]
        case (.some(let end), _): ["No smaller copy was made."] + end.lines
        case (nil, .passed):
            standing == .replacement
                ? ["A smaller copy is ready to compare with its original."]
                : ["A smaller copy was saved.", standing?.line].compactMap(\.self)
        case (nil, .failed): ["A smaller copy failed its check. It stays in your library."]
        case (nil, .unread): ["The copy’s file could not be read, so it has not been checked."]
        }
    }
}
