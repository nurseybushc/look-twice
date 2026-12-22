import Foundation

/// What the screens show besides the index and the queue.
public struct EngineStatus: Hashable, Sendable {
    public var access = PhotosAccess.notAsked
    /// false until unfinished work is settled and what the app can no longer fetch is erased. No screen of
    /// the library loads before that.
    public var isReady = false
    public var isAnalyzing = false
    /// Settings, month progress, and the notices the user has not seen.
    public var app = AppState()

    public init() {}
}

/// Runs the modules together, in the order the spec fixes: access, then a replaced library, then
/// unfinished work, then the index and everything built on it, and the watch on earlier batches last.
///
/// The screens and the test driver call the same functions: decisions and deletes on `queue`, copy jobs
/// on `copies`, everything else here.
public actor ReviewEngine {
    /// What the engine runs on. The app hands it Photos, and the sample tour and the tests a fake.
    public struct Parts: Sendable {
        public var library: any PhotoLibrary
        /// nil while the real-delete gate is closed.
        public var deleter: (any PhotoDeleter)?
        public var saver: any CopySaver
        public var exporter: any CopyExporter
        public var files: any ItemFiles
        public var analyzer: any ImageAnalyzer
        public var store: any Store
        public var attemptJournal: any JournalStorage
        public var copyJournal: any JournalStorage
        public var gates: Gates
        public var conditions: any WorkConditions = AlwaysAllowed()
        /// Holds the temporary file of a copy job.
        public var workspace: URL
        public var freeSpace: @Sendable () -> Int64? = { nil }
        public var calendar = Calendar.current
        public var now: @Sendable () -> Date = { Date() }
        public var rules = ContractRules()

        public init(
            library: any PhotoLibrary, deleter: (any PhotoDeleter)?, saver: any CopySaver, exporter: any CopyExporter,
            files: any ItemFiles, analyzer: any ImageAnalyzer, store: any Store, attemptJournal: any JournalStorage,
            copyJournal: any JournalStorage, gates: Gates, workspace: URL
        ) {
            self.library = library
            self.deleter = deleter
            self.saver = saver
            self.exporter = exporter
            self.files = files
            self.analyzer = analyzer
            self.store = store
            self.attemptJournal = attemptJournal
            self.copyJournal = copyJournal
            self.gates = gates
            self.workspace = workspace
        }
    }

    public nonisolated let gates: Gates
    public nonisolated let queue: DeleteQueue
    public nonisolated let copies: CopyMaker
    public nonisolated let index: Indexer
    public nonisolated let status = Broadcast(EngineStatus())

    private let library: any PhotoLibrary
    private let store: any Store
    private let copyJournal: CopyJournal
    private let similarity: SimilarityEngine
    private let sizes: SizeProvider
    private let calendar: Calendar

    private var app: AppState { didSet { if app != oldValue { saveApp() } } }
    /// Look-alike groups are still those of another level, so the next groups clear the decisions made on them.
    private var levelChanged = false
    private var lastTask: Task<Void, Never>?
    private var analysis: Task<Void, Never>?
    private var listening: Task<Void, Never>?

    public init(_ parts: Parts) async throws {
        gates = parts.gates
        library = parts.library
        store = parts.store
        calendar = parts.calendar
        copyJournal = try CopyJournal(parts.copyJournal)
        queue = try await DeleteQueue(
            library: parts.library, deleter: parts.deleter, store: parts.store, journal: parts.attemptJournal,
            copies: copyJournal, gates: parts.gates, rules: parts.rules, now: parts.now)
        copies = CopyMaker(
            library: parts.library, saver: parts.saver, exporter: parts.exporter, files: parts.files,
            journal: copyJournal, queue: queue, gates: parts.gates, conditions: parts.conditions,
            workspace: parts.workspace, freeSpace: parts.freeSpace, rules: parts.rules, now: parts.now)
        index = try Indexer(library: parts.library, store: parts.store)
        similarity = SimilarityEngine(
            analyzer: parts.analyzer, store: parts.store, gates: parts.gates, conditions: parts.conditions,
            rules: parts.rules)
        sizes = SizeProvider(files: parts.files, conditions: parts.conditions)
        app = try parts.store.appState() ?? AppState()
    }

    // MARK: Events

    /// The app was launched. Call it once, before any screen shows the library.
    public func start() async {
        let level = groupingLevel
        levelChanged = queue.updates.value.groups.contains { group in
            if case .lookAlike(let used) = group.kind { used != level } else { false }
        }
        enqueue { await $0.catchUp(afterLaunch: true) }
        listening = Task { [library, weak self] in
            for await notice in library.notices() { await self?.libraryChanged(notice) }
        }
        await lastTask?.value
    }

    /// The app came back from the background, or the user has just answered the access prompt.
    public func enterForeground() async {
        enqueue { await $0.catchUp(afterLaunch: false) }
        await lastTask?.value
    }

    /// Photos reports a change. An open final review that it touches is void when this returns. The index
    /// and the groups follow.
    public func libraryChanged(_ notice: LibraryNotice) async {
        // After a cut in access, unfinished work is settled before the queue drops anything.
        if library.access() == app.accessLastSeen { await queue.libraryChanged(notice) }
        enqueue { await $0.follow(notice) }
    }

    /// Returns once everything that has happened so far has been worked through, analysis included.
    public func finishWork() async {
        await lastTask?.value
        await analysis?.value
    }

    /// Stops listening and analyzing. What was found so far is stored.
    public func stop() {
        listening?.cancel()
        analysis?.cancel()
    }

    // MARK: Settings and notices

    /// The level in use. A level whose gate has closed since falls back to one that is open.
    public var groupingLevel: GroupingLevel? {
        gates.levels[app.level] != nil ? app.level : (gates.offeredLevels.contains(.standard) ? .standard : gates.offeredLevels.first)
    }

    /// Regroups from the stored distances, and clears the group decisions of look-alike groups.
    public func setLevel(_ level: GroupingLevel) {
        guard gates.levels[level] != nil, level != groupingLevel else { return }
        app.level = level
        levelChanged = true
        analyze()
    }

    public func setSharesLibrary(_ shares: Bool?) { app.sharesLibrary = shares }

    /// Freezes a list for the final review. A user who shares a library has to tick that statement.
    public func openReview(of items: [ItemID]) async -> ReviewOpening {
        await queue.openReview(of: items, sharesLibrary: app.sharesLibrary == true)
    }

    /// The user has seen a notice, so it does not come back.
    public func dismiss(_ notice: Notice) { app.notices.removeAll { $0 == notice } }

    /// The month review has passed this item, or `false` to undo that.
    public func setReviewed(_ isReviewed: Bool, _ item: ItemID, in month: YearMonth) {
        if isReviewed {
            app.months[month, default: MonthProgress()].reviewed.insert(item)
        } else {
            app.months[month]?.reviewed.remove(item)
        }
    }

    /// Reads a file's length on the user's request. Never downloads.
    public func measure(_ item: ItemID) async throws(ItemFileError) {
        let rows = index.state.value.rows
        let size = try await sizes.measure(item)
        await index.record([item: AnalysisUpdate.Finding(size: size)], about: rows)
    }

    // MARK: Catching up

    private func catchUp(afterLaunch: Bool) async {
        let accessChanged = await checkAccess()
        guard seesLibrary else { return updateStatus { $0.isReady = true } }
        if await isReplaced() {
            await startOver()
        } else if afterLaunch {
            if let summary = await queue.reconcile(as: .unanswered) { tell(.attemptSettled(summary)) }
            if await copies.settle() { tell(.copyMayBeSaved) }
            // Nobody saw what changed while the app was closed, so every change counts as an edit.
            await queue.validate()
        }
        updateStatus { $0.isReady = true }

        // The token is taken before anything is read, so a change that comes in meanwhile is seen twice
        // and not missed.
        let token = library.historyToken()
        let history = app.historyToken.flatMap { try? library.history(since: $0) }
        if !afterLaunch { await queue.libraryChangedWhileAway(history?.touched) }
        if let history, !accessChanged {
            await index.apply(history.touched)
        } else {
            await index.reconcile()
        }
        await followIndex(to: token)
    }

    private func follow(_ notice: LibraryNotice) async {
        let accessChanged = await checkAccess()
        guard seesLibrary else { return }
        if !notice.isComplete, await isReplaced() { await startOver() }
        if accessChanged { await queue.validate() }
        let token = library.historyToken()
        if notice.isComplete, !accessChanged {
            await index.apply(notice.touched, kinds: notice.kinds)
        } else {
            await index.reconcile()
        }
        await followIndex(to: token)
    }

    /// Brings everything built on the index up to date with it.
    private func followIndex(to token: HistoryToken?) async {
        if await index.isSaved { app.historyToken = token }
        forgetReviewedItemsOutOfView()
        await queue.update(pairs: index.pairs())
        await copies.rereadTouchedCopies()
        analyze()
        let missing = await queue.missingSupports()
        for notice in missing { tell(notice) }
        await queue.reported(missing)
    }

    // MARK: Access and replaced libraries

    /// Compares access with the level last seen. When it shrank, unfinished work is settled first, and
    /// only then is anything erased.
    /// - Returns: whether it changed.
    private func checkAccess() async -> Bool {
        let access = library.access()
        // With no level on record, whatever is stored was stored at full access.
        let storesItems = await !queue.knownItems.isEmpty || !index.state.value.rows.isEmpty
        let last = app.accessLastSeen ?? (storesItems ? .full : .notAsked)
        defer { updateStatus { $0.access = access } }
        guard access != last else {
            app.accessLastSeen = access
            return false
        }
        if access.reach < last.reach {
            analysis?.cancel()
            if let summary = await queue.reconcile(as: .accessReduced) { tell(.attemptSettled(summary)) }
            if await copies.settle() { tell(.copyMayBeSaved) }
            if access.reach == 0 {
                await erase(keepingCounts: true)
            } else {
                await queue.forgetUnreachable()
                await index.forgetUnreachable()
                await similarity.forget(except: Set(index.state.value.rows.keys))
                forgetReviewedItemsOutOfView()
            }
        }
        app.accessLastSeen = access
        return true
    }

    private var seesLibrary: Bool { (app.accessLastSeen?.reach ?? 0) > 0 }

    private func forgetReviewedItemsOutOfView() {
        let rows = index.state.value.rows
        app.months = app.months.mapValues { MonthProgress(reviewed: $0.reviewed.filter { rows[$0] != nil }) }
            .filter { !$0.value.reviewed.isEmpty }
    }

    /// A local identifier is valid on one device only. When the history is unavailable and nothing stored
    /// can be fetched, this is a different library, and none of the old one's photos was deleted.
    private func isReplaced() async -> Bool {
        if let token = app.historyToken, (try? library.history(since: token)) != nil { return false }
        return await !index.reachesLibrary(queue.knownItems)
    }

    private func startOver() async {
        let access = app.accessLastSeen
        let summary = await queue.reconcile(as: .libraryReplaced)
        _ = await copies.settle()
        await erase(keepingCounts: false)
        app.accessLastSeen = access
        app.notices = (summary.map { [.attemptSettled($0)] } ?? []) + [.libraryReplaced]
    }

    /// Erases the store and both journals, and settings with them. Notices the user has not seen stay.
    private func erase(keepingCounts: Bool) async {
        analysis?.cancel()
        let notices = app.notices
        try? store.erase()
        await queue.erase(keepingCounts: keepingCounts)
        try? copyJournal.erase()
        await index.forget()
        await similarity.forget()
        levelChanged = false
        var fresh = AppState()
        fresh.notices = notices
        app = fresh
    }

    // MARK: Analysis

    /// Starts the analysis over from what is stored. Everything it had found so far is kept.
    private func analyze() {
        analysis?.cancel()
        let input = SimilarityEngine.Input(
            rows: index.state.value.rows, pairs: queue.updates.value.pairs, level: groupingLevel,
            groups: queue.updates.value.groups)
        updateStatus { $0.isAnalyzing = true }
        analysis = Task { [sizes, similarity] in
            await sizes.readTracks(input.rows) { await self.take($0, from: input) }
            await similarity.update(input) { await self.take($0, from: input) }
            if !Task.isCancelled { updateStatus { $0.isAnalyzing = false } }
        }
    }

    private func take(_ update: AnalysisUpdate, from input: SimilarityEngine.Input) async {
        guard !Task.isCancelled else { return }
        await index.record(update.findings, about: input.rows)
        guard let groups = update.groups, !Task.isCancelled else { return }
        await queue.update(groups: groups, levelChanged: levelChanged)
        levelChanged = false
    }

    // MARK: Steps

    /// Events are worked through one at a time, in the order they came.
    private func enqueue(_ work: @escaping @Sendable (isolated ReviewEngine) async -> Void) {
        lastTask = Task { [lastTask] in
            await lastTask?.value
            await work(self)
        }
    }

    private func tell(_ notice: Notice) {
        if !app.notices.contains(notice) { app.notices.append(notice) }
    }

    private func saveApp() {
        try? store.save(appState: app)
        updateStatus { $0.app = app }
    }

    private func updateStatus(_ change: (inout EngineStatus) -> Void) {
        var new = status.value
        change(&new)
        if new != status.value { status.send(new) }
    }
}
