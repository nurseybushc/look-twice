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
    private(set) var isCancelling = false
    /// The copies that Check again is reading. That goes on while the user is on another screen.
    var checking: Set<ItemID> = []

    @ObservationIgnored private var making: Task<CopyRecord, any Error>?

    /// Nothing is running, waiting or left to be read.
    var isEmpty: Bool { current == nil && waiting.isEmpty && refused.isEmpty }
    /// What is being made, and what waits after it.
    var items: [ItemID] { ([current].compactMap(\.self) + waiting).map(\.item) }
    func holds(_ item: ItemID) -> Bool { items.contains(item) }

    func add(_ jobs: [Job], in session: Session) {
        let items = Set(jobs.map(\.item))
        waiting.removeAll { items.contains($0.item) }
        refused.removeAll { items.contains($0.id) }
        waiting += jobs.filter { $0.item != current?.item }
        if current == nil { Task { await work(in: session) } }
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

    private func work(in session: Session) async {
        while current == nil, !waiting.isEmpty {
            let job = waiting.removeFirst()
            current = job
            let task = Task {
                try await session.engine.copies.make(job.kind, of: job.item, overriding: job.isOverriding)
            }
            making = task
            do {
                let record = try await task.value
                var lines = record.outcome(await standing(of: record, in: session))
                if isCancelling, record.check != nil { lines.insert("It was too late to cancel.", at: 0) }
                session.say(lines)
            } catch {
                let reason = error as? CopyRefusal ?? .unavailable
                refused.append(Refused(job: job, reason: reason))
                session.say(reason.line)
            }
            making = nil
            current = nil
            isCancelling = false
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
    /// What came of a job, for the moment it ends. The copies screen says more.
    /// - Parameter standing: how the copy stands by then. Photos can touch a new item at once, and one that passed its
    ///   check can't be compared until its file was read again.
    func outcome(_ standing: CopyStanding?) -> [LocalizedStringResource] {
        switch (end, check) {
        // The copy or its original left the library, or access was cut, and Photos may have been saving the copy at that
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
