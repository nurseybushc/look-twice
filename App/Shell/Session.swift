import LookTwiceCore
import SwiftUI

/// One library on screen: the engine that runs it, its pictures, and what the engine has published last.
///
/// The user's real library has one, and so does the sample library. Screens read from it and act through
/// it, and hold no copy of what is queued.
@Observable
final class Session {
    let engine: ReviewEngine
    let pictures: Pictures
    /// Only the sample library has one. For the user's own, iOS asks.
    let samplePrompt: SamplePrompt?
    var isSample: Bool { samplePrompt != nil }

    private(set) var index = IndexState()
    private(set) var queue = QueueState()
    private(set) var status = EngineStatus()
    private(set) var copying: CopyProgress?

    /// What the last tap did besides the obvious, or why it did nothing.
    var message: Message?
    /// A protected item the user wants to queue, until they have confirmed it.
    var override: Override?

    private var reading: [Task<Void, Never>] = []

    init(engine: ReviewEngine, media: any ItemMedia, samplePrompt: SamplePrompt? = nil) {
        self.engine = engine
        self.samplePrompt = samplePrompt
        pictures = Pictures(media)
    }

    /// Settles what was left unfinished, then keeps this session up to date until `stop`.
    func start() async {
        reading = [
            follow(engine.queue.updates) { $0.queue = $1 },
            follow(engine.status) { $0.status = $1 },
            follow(engine.copies.progress) { $0.copying = $1 },
            // Every batch of a scan publishes the whole index, which is more often than a screen can use.
            follow(engine.index.state, atMostEvery: .milliseconds(300)) { $0.index = $1 },
        ]
        await engine.start()
    }

    func stop() async {
        for task in reading { task.cancel() }
        samplePrompt?.answer(.dontAllow)
        await engine.stop()
    }

    private func follow<Value: Sendable>(
        _ source: Broadcast<Value>, atMostEvery pause: Duration = .zero, _ take: @escaping (Session, Value) -> Void
    ) -> Task<Void, Never> {
        Task { [weak self] in
            for await value in source.values() {
                guard let self else { return }
                take(self, value)
                if pause > .zero { try? await Task.sleep(for: pause) }
            }
        }
    }

    // MARK: What this build offers

    /// A place whose gate is closed is not there at all.
    func places(among places: [Place]) -> [Place] {
        places.filter {
            switch $0 {
            case .utility: engine.gates.utilityList
            case .copies: engine.gates.copyJobs
            default: true
            }
        }
    }

    // MARK: Decisions

    func isQueued(_ item: ItemID) -> Bool { queue.decisions[item].map { $0.stale == nil } ?? false }

    /// Queues one item. A protected one is asked about first.
    func delete(_ item: ItemID, from source: DecisionSource, overriding: Bool = false) async {
        do {
            say(try await engine.queue.delete(item, from: source, overriding: overriding).line)
        } catch .needsOverride(let protections) {
            override = Override(item: item, source: source, protections: protections)
        } catch {
            say(error.line)
        }
    }

    func keep(_ item: ItemID) async {
        await act { queue throws(DecisionRefusal) in try await queue.keep(item) }
    }

    func queueOthers(in group: PhotoGroup.ID) async {
        do { say(try await engine.queue.queueOthers(in: group).line) } catch { say(error.line) }
    }

    func makeKeeper(_ item: ItemID, in group: PhotoGroup.ID) async {
        await act { queue throws(DecisionRefusal) in try await queue.makeKeeper(item, in: group) }
    }

    func keepAll(in group: PhotoGroup.ID) async {
        await act { queue throws(DecisionRefusal) in try await queue.keepAll(in: group) }
    }

    func setReviewed(_ isReviewed: Bool, _ group: PhotoGroup.ID) async {
        await act { queue throws(DecisionRefusal) in try await queue.setReviewed(isReviewed, group) }
    }

    /// Queues an original as replaced by its copy.
    func queueOriginal(of copy: ItemID, overriding: Bool = false) async {
        do {
            say(try await engine.queue.deleteOriginal(replacedBy: copy, overriding: overriding).line)
        } catch .needsOverride(let protections) {
            override = Override(item: copy, source: .copies, protections: protections, isOriginalOfCopy: true)
        } catch {
            say(error.line)
        }
    }

    /// Queues what the user has just confirmed all the same.
    func carryOut(_ override: Override) async {
        if override.isOriginalOfCopy {
            await queueOriginal(of: override.item, overriding: true)
        } else {
            await delete(override.item, from: override.source, overriding: true)
        }
    }

    private func act(_ work: (DeleteQueue) async throws(DecisionRefusal) -> Void) async {
        do { try await work(engine.queue) } catch { say(error.line) }
    }

    /// Shows one line at the foot of the screen, and reads it out for VoiceOver.
    func say(_ line: LocalizedStringResource?) {
        guard let line else { return }
        message = Message(line: line)
        AccessibilityNotification.Announcement(String(localized: line)).post()
    }
}

struct Message: Identifiable, Equatable {
    let id = UUID()
    let line: LocalizedStringResource
}

struct Override: Identifiable {
    /// The protected item, or the copy whose original is protected.
    let item: ItemID
    let source: DecisionSource
    let protections: Set<Protection>
    var isOriginalOfCopy = false

    var id: ItemID { item }
}
