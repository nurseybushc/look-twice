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
    let copyRunner = CopyRunner()
    /// For buttons that take their own row or card away, so the next one comes up under the finger.
    let taps = Taps()
    /// Only the sample library has one. For the user's own, iOS asks.
    let samplePrompt: SamplePrompt?
    var isSample: Bool { samplePrompt != nil }
    /// Only the user's own library has one.
    @ObservationIgnored var counts: CountsWriter?

    private(set) var index = IndexState() {
        didSet {
            // The engine forgets the months as well when access is lost or the library is another one.
            if index.rows.isEmpty { monthRuns = [:] }
            refresh()
        }
    }
    private(set) var queue = QueueState() { didSet { refresh() } }
    private(set) var status = EngineStatus() { didSet { refresh() } }
    /// A job that starts or ends changes the list of copies. Its progress does not.
    private(set) var copying: CopyProgress? {
        didSet {
            copyRunner.follow(copying)
            if copying?.job != oldValue?.job { refresh() }
        }
    }
    private(set) var overview = Overview() { didSet { copyRunner.handOver(in: self) } }
    /// The names of the files in each RAW photo shown so far. The index keeps no names.
    private(set) var filesInRAW: [ItemID: [String]] = [:]

    /// What the last tap did besides the obvious, or why it did nothing.
    var message: Message?
    /// A protected item the user wants to queue, until they have confirmed it.
    var override: Override?
    /// The final review on screen, or the request it sent. It is here and not in the queue screen because
    /// resizing a window can swap the whole layout, and a request has to outlive that.
    var review: FinalReview?
    /// A final review is being opened. A large batch takes seconds.
    var isOpeningReview = false
    /// How far the user has come in the months opened so far.
    @ObservationIgnored private var monthRuns: [MonthReview.Month.ID: MonthRun] = [:]

    private var reading: [Task<Void, Never>] = []
    /// What of the engine's start is still to come, once the first screen is up.
    private var starting: Task<Void, Never>?
    private(set) var isStarting = false
    /// This start reads the whole library again: the last read was cut short, or access is limited, where every start
    /// does. What is on screen until its end is from the last time.
    private var readsEverything = false
    private var refreshing: Task<Void, Never>?
    private var isOutOfDate = false

    init(engine: ReviewEngine, media: any ItemMedia, samplePrompt: SamplePrompt? = nil) {
        self.engine = engine
        self.samplePrompt = samplePrompt
        pictures = Pictures(media)
    }

    /// Settles what was left unfinished, then keeps this session up to date until `stop`. It returns once a screen
    /// may show the library. The user's own can take a while to read, and that goes on while the screen is up.
    func start() async {
        isStarting = true
        starting = Task {
            await engine.start()
            catchUp()
            index = engine.index.state.value
            isStarting = false
        }
        if isSample {
            // So few that they are read before anybody sees it.
            await starting?.value
        } else {
            for await now in engine.status.values() where now.isReady { break }
            catchUp()
            index = engine.index.state.value
            // The token is stored once the whole index is.
            readsEverything = status.app.historyToken == nil || status.access == .limited
        }
        await workOut()
        reading = [
            follow(engine.queue.updates) { $0.queue = $1 },
            follow(engine.status) { $0.status = $1 },
            follow(engine.copies.progress) { $0.copying = $1 },
            // Every batch of a scan publishes the whole index, which is more often than a screen can use.
            follow(engine.index.state, atMostEvery: .milliseconds(300)) { $0.index = $1 },
        ]
    }

    func stop() async {
        // Once the library is read, the engine starts to compare the photos. So it is stopped after that.
        await starting?.value
        copyRunner.stop()
        samplePrompt?.answer(.dontAllow)
        await engine.stop()
        await engine.finishWork()
        // The readers go last, when nothing is on its way to them any more.
        for task in reading { task.cancel() }
        refreshing?.cancel()
    }

    private func follow<Value: Sendable>(
        _ source: Broadcast<Value>, atMostEvery pause: Duration = .zero, _ take: @escaping (Session, Value) -> Void
    ) -> Task<Void, Never> {
        Task { [weak self] in
            for await _ in source.values() {
                guard let self else { return }
                // The value that woke this up can be older than what `start` took over.
                take(self, source.value)
                if pause > .zero { try? await Task.sleep(for: pause) }
            }
        }
    }

    /// Takes over what the engine says now. The readers can be a moment behind it.
    func catchUp() {
        queue = engine.queue.updates.value
        status = engine.status.value
    }

    /// Works the overview out again, one round at a time. Changes that come in meanwhile share the next round.
    private func refresh() {
        counts?.follow(status)
        isOutOfDate = true
        // `start` works out the first one. Two at the same time could end with the older one on screen.
        guard refreshing == nil, !isStarting || !reading.isEmpty else { return }
        refreshing = Task { [weak self] in
            while let self, isOutOfDate, !Task.isCancelled {
                isOutOfDate = false
                let time = await ContinuousClock().measure { await workOut() }
                try? await Task.sleep(for: Self.rest(after: time))
            }
            self?.refreshing = nil
        }
    }

    /// A large library takes longer, and a scan changes it all the time. The limit is for a round in which iOS stops
    /// the app: that one lasts until the user comes back, and the lists would then stand still for hours.
    static func rest(after round: Duration) -> Duration { min(max(.milliseconds(200), round * 3), .seconds(2)) }

    private func workOut() async {
        // A library that is read again keeps the rows it has, so it is whole once none is missing.
        let isWhole = !isReading || index.reading.map { index.rows.count >= $0.total } ?? false
        overview = await Overview.of(index, queue, status, engine.copies.records, gates: engine.gates)
        hasWholeLibrary = isWhole
    }

    func readFiles(inRAW row: AssetRow) async {
        guard row.state.isRAW, filesInRAW[row.id] == nil else { return }
        filesInRAW[row.id] = await engine.item(row.id)?.files.compactMap(\.name)
    }

    // MARK: How much is known

    /// The library is being read from the start, so numbers and lists still grow.
    var isReading: Bool {
        if !status.isReady || index.reading != nil { return true }
        guard index.rows.isEmpty else { return isStarting && readsEverything }
        // Without a token a library with no items is not an empty one yet. The index can also come in here a moment
        // after the token does.
        return isStarting || status.app.historyToken == nil || !engine.index.state.value.rows.isEmpty
    }
    /// Nothing can be said about the library yet: it is being read, or what was read is being worked out.
    var isGathering: Bool {
        isReading || overview.lists.isEmpty || (overview.report.library.count == 0 && !index.rows.isEmpty)
    }
    /// More groups may come. Bursts are among them, whichever levels are offered.
    var mayFindGroups: Bool { isGathering || status.isAnalyzing }
    /// The lists and months hold every item, also while the library is read again. It changes together with the
    /// overview, so that nobody takes a part for the whole.
    private(set) var hasWholeLibrary = false

    // MARK: Months

    func run(of month: MonthReview.Month) -> MonthRun {
        if let run = monthRuns[month.id] { return run }
        let run = MonthRun(month, answered: status.app.months[month.month]?.reviewed ?? [])
        monthRuns[month.id] = run
        return run
    }

    // MARK: What this build offers

    /// A place whose gate is closed is not there at all.
    func places(among places: [Place]) -> [Place] { places.filter(engine.gates.offers) }

    // MARK: Decisions

    /// An alert is up: whether to queue a protected item, or what the tour asks in the place of iOS. It is answered
    /// before a key can reach the screen behind it, or anything else comes up.
    var isAsking: Bool { override != nil || samplePrompt?.count != nil }

    func isQueued(_ item: ItemID) -> Bool { queue.decisions[item].map { $0.stale == nil } ?? false }
    func locks(on row: AssetRow) -> Set<Lock> { queue.locks.on(row) }
    /// A locked item has a mark that says why there is no Delete.
    func canDelete(_ row: AssetRow) -> Bool { locks(on: row).isEmpty && !isQueued(row.id) }
    /// An item in an open request may be gone already, so it can't be kept.
    func canKeep(_ row: AssetRow) -> Bool {
        queue.decisions[row.id] != nil && !locks(on: row).contains(.unresolvedAttempt)
    }

    /// Queues one item. A protected one is asked about first.
    func delete(_ item: ItemID, from source: DecisionSource, overriding shown: Set<Protection> = []) async {
        defer { catchUp() }
        do throws(DecisionRefusal) {
            say(try await engine.queue.delete(item, from: source, overriding: shown).lines)
        } catch .needsOverride(let protections) {
            override = Override(item: item, source: source, protections: protections)
        } catch {
            say(error.line)
        }
    }

    func keep(_ item: ItemID) async {
        await act { queue throws(DecisionRefusal) in try await queue.keep(item) }
    }

    func queueOthers(in group: PhotoGroup) async {
        await act { queue throws(DecisionRefusal) in
            say(try await queue.queueOthers(in: group.id, keeping: group.keeper).lines)
        }
    }

    /// Leaves queued items out of the next batch, or takes them back in.
    func leaveOut(_ isLeftOut: Bool, _ decisions: [Decision]) async {
        await engine.queue.leaveOut(isLeftOut, decisions.map(\.item))
    }

    /// Queues an original as replaced by its copy.
    func queueOriginal(of copy: ItemID, overriding shown: Set<Protection> = []) async {
        defer { catchUp() }
        do throws(DecisionRefusal) {
            say(try await engine.queue.deleteOriginal(replacedBy: copy, overriding: shown).lines)
        } catch .needsOverride(let protections) {
            let original = engine.copies.records.first { $0.pairedCopy == copy }?.original
            override = Override(item: original ?? copy, source: .copies, protections: protections, copy: copy)
        } catch {
            say(error.line)
        }
    }

    /// Takes a copy job that saved nothing off the list.
    func dismissCopyJob(_ id: UUID) async {
        await engine.copies.dismiss(id)
        refresh()
    }

    /// What is asked before a protected item is queued. It names the item, because the row or card it was on can have
    /// moved under the user's finger.
    func question(_ override: Override) -> String {
        let row = index.rows[override.item]
        // With its number in the group only where the screen shows that one. A month counts its photos in its own way,
        // and a list doesn’t count them.
        let isInGroup = [.groups, .compare].contains(override.source)
        let name = isInGroup ? row.map(spokenName(of:)) : row?.spokenName
        return [name, override.protections.overrideQuestion].compactMap(\.self).joined(separator: "\n")
    }

    /// What the tour says beside its own question: what Confirm does with the user's own library in this version. The
    /// tour has the gates of the app.
    var aboutOwnDeletes: LocalizedStringResource {
        engine.gates.realDeletes
            ? "With your own library, iOS asks here in its own words, and you can still say no."
            : Gates.deletesAreOff
    }

    /// Queues what the user has just confirmed all the same. That covers what the question named and no more.
    func carryOut(_ override: Override) async {
        if let copy = override.copy {
            await queueOriginal(of: copy, overriding: override.protections)
        } else {
            await delete(override.item, from: override.source, overriding: override.protections)
        }
    }

    /// Has the queue do something, and says why when it refuses.
    /// - Returns: whether it was done.
    @discardableResult
    func act(_ work: (DeleteQueue) async throws(DecisionRefusal) -> Void) async -> Bool {
        defer { catchUp() }
        do {
            try await work(engine.queue)
            return true
        } catch {
            say(error.line)
            return false
        }
    }

    func say(_ line: LocalizedStringResource) { say([line]) }

    /// Shows this at the foot of the screen for a while, and reads it out for VoiceOver.
    func say(_ lines: [LocalizedStringResource]) {
        guard !lines.isEmpty else { return }
        let message = Message(text: lines.map { String(localized: $0) }.joined(separator: " "))
        self.message = message
        AccessibilityNotification.Announcement(message.text).post()
        // Here and not on the screen: the user can go on to another one, or look at the other library meanwhile.
        Task {
            // Long enough to notice it and to read it through.
            try? await Task.sleep(for: .seconds(4 + Double(message.text.count) / 15))
            if self.message == message { self.message = nil }
        }
    }
}

struct Message: Equatable {
    let id = UUID()
    let text: String
}

struct Override {
    /// The protected item.
    let item: ItemID
    let source: DecisionSource
    let protections: Set<Protection>
    /// The copy it is to be replaced by.
    var copy: ItemID?
}
