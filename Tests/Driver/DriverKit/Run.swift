import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake

/// Plays one script on a `ReviewEngine`.
///
/// It makes each event happen, waits until everything that came of it is over, and says how things stand. It knows no
/// rule of the contracts and puts nothing right: whether an event was refused is up to the app, except where there is
/// nothing it could be asked about, such as a group that does not exist.
public actor Run {
    public nonisolated let world: World
    private let script: Script

    /// nil while the app is killed.
    private var engine: ReviewEngine?
    /// The last final review that opened.
    private var review: Snapshot?
    /// Requests Photos has not answered, oldest first.
    private var prompts: [Prompt] = []
    /// Those it never will.
    private var silent: [Prompt] = []
    /// Copy jobs that stand still. There can be two only with rule C6 switched off.
    private var jobs: [Job] = []
    /// Notices the script holds back, oldest first.
    private var late: [LibraryNotice] = []
    /// What came of a request that Photos answered during this event.
    private var answered: AttemptSummary?
    /// How many requests there were before this event.
    private var requests = 0

    private struct Prompt {
        let pause: Pause<PromptChoice>
        let confirmation: Task<Confirmation, any Error>
    }
    private struct Job {
        let pause: Pause<Bool>
        let work: Task<CopyRecord, any Error>
    }

    /// Why nothing came of an event.
    private struct Refused: Error {
        let reason: String
        init(_ reason: String) { self.reason = reason }
    }

    public init(_ script: Script) {
        self.script = script
        world = World(script.scenario)
    }

    // MARK: The events

    /// What each event does. What the user does goes through the functions that the screens call.
    private func perform(_ verb: String, _ rest: inout Arguments) async throws {
        switch verb {
        // The user
        case "delete":
            try await app.queue.delete(rest.id(), from: .months, overriding: rest.overridden())
        case "queue_others":
            let shown = try group(of: rest.id())
            try await app.queue.queueOthers(in: shown.id, keeping: shown.keeper)
        case "keep":
            try await app.queue.keep(rest.id())
        case "make_keeper":
            let id = try rest.id()
            try await app.queue.makeKeeper(id, in: group(of: id).id)
        case "keep_all":
            try await app.queue.keepAll(in: group(of: rest.id()).id)
        case "unreview":
            try await app.queue.setReviewed(false, group(of: rest.id()).id)
        case "queue_original":
            try await app.queue.deleteOriginal(replacedBy: rest.id(), overriding: rest.overridden())
        case "freeze":
            switch try await app.openReview(of: rest.next().array().map { try ItemID($0.string()) }) {
            case .opened(let list, _): review = list
            case .refused(let refusal, _): throw Refused(name(of: refusal))
            }
        case "close_review":
            try await app.queue.closeReview(review?.id ?? UUID())
        case "confirm":
            try await confirm()
        case "prompt":
            try await answer(rest.next().word(of: Self.answers))
        case "level":
            let level = try rest.next().word(of: Scenario.levels)
            try await app.setLevel(level)
            guard try await app.groupingLevel == level else { throw Refused("levelNotOffered") }
        case "copy":
            try await runJob(Order(&rest))
        case "copy_begin":
            try await beginJob(Order(&rest))
        case "copy_end":
            if jobs.isEmpty { throw Refused("noJob") }
            await endJobs()
        case "copy_killed":
            let order = try Order(&rest), moment = try rest.next().word(of: Self.moments)
            // The app is gone whether or not the job came that far.
            do { try await runJob(order, .kill(moment)) } catch {
                await kill()
                throw error
            }
            await kill()
        case "copy_unjournaled":
            try await runJob(Order(&rest), .fullDisk)
        case "copy_lossy":
            try await runJob(Order(&rest), .loss)
        case "check_again":
            try await app.copies.checkAgain(rest.id())
        case "shares":
            try await app.setSharesLibrary(rest.next().bool())

        // Photos
        case "edit": library.edit(try item(&rest))
        case "revert": library.revert(try item(&rest))
        case "favorite": library.setFavorite(true, try item(&rest))
        case "unfavorite": library.setFavorite(false, try item(&rest))
        case "pick", "unpick":
            let id = try item(&rest)
            guard library[id]?.item.burst != nil else { throw Refused("noBurst") }
            library.setPicked(verb == "pick", id)
        case "set_date":
            let id = try item(&rest)
            library.setDate(Item.date(atSecond: try rest.next().number()), id)
        case "touch": library.touch(try item(&rest))
        case "rewrite": world.rewrite(try item(&rest))
        case "remove": library.remove([try item(&rest)])
        case "hide": library.setHidden(true, try item(&rest))
        case "unhide": library.setHidden(false, try item(&rest))
        case "add":
            let item = try Item(rest.next())
            guard library[item.id] == nil else { throw Refused("itemExists") }
            world.add(item)
        case "select", "deselect":
            library.setSelected(verb == "select", try item(&rest))
            // At any other access the selection changes nothing the app could be told.
            if library.access() != .limited { _ = library.takeNotices() }
        case "access":
            let access = try rest.next().word(of: Scenario.access)
            if access != library.access() { library.setAccess(access) }
        case "replace_ids":
            world.replaceIdentifiers()
        case "lose_history":
            library.loseHistory()
            await tell(.withoutDetails)
        case "deliver":
            let item = rest.isEmpty ? nil : try rest.id()
            let due = late.filter { notice in item.map(notice.touched.contains) ?? true }
            late.removeAll(where: due.contains)
            for notice in due { await tell(notice) }

        // The app
        case "kill":
            _ = try app
            await kill()
        case "launch":
            if engine != nil { throw Refused("appIsRunning") }
            try await launch()
        case "foreground":
            try await app.enterForeground()
        case "wait":
            world.clock.advance(by: try rest.next().number() * 24 * 60 * 60)

        default: throw Malformed("there is no event \"\(verb)\"")
        }
    }

    /// The events whose notice can come late.
    private static let canBeLate: Set<String> = [
        "edit", "revert", "favorite", "unfavorite", "pick", "unpick", "set_date", "touch", "rewrite", "remove", "hide",
        "unhide", "add",
    ]
    private static let answers: [String: PromptChoice?] = [
        "success": .delete, "refuse": .dontAllow, "error": .fail(.error(about: [])), "never": nil,
    ]
    private static let moments = Dictionary(uniqueKeysWithValues: Trouble.Moment.allCases.map { ($0.rawValue, $0) })

    private var library: FakeLibrary { world.library }
    private var app: ReviewEngine {
        get throws {
            guard let engine else { throw Refused("appIsKilled") }
            return engine
        }
    }

    /// An item that something can happen to in Photos.
    private func item(_ rest: inout Arguments) throws -> ItemID {
        let id = try rest.id()
        guard library[id] != nil else { throw Refused("noSuchItem") }
        return id
    }

    /// The group that holds this photo, as it is on screen.
    private func group(of item: ItemID) throws -> PhotoGroup {
        guard let group = try app.queue.updates.value.groups.first(where: { $0.members.contains(item) }) else {
            throw Refused("noGroup")
        }
        return group
    }

    // MARK: Playing

    /// Launches the app for the first time.
    public func start() async throws -> Step {
        try await launch()
        await engine?.setLevel(script.scenario.level)
        await engine?.setSharesLibrary(script.scenario.sharesLibrary)
        await engine?.finishWork()
        return await step(after: nil, "ok")
    }

    public func play(_ event: [JSON]) async throws -> Step {
        var rest = Arguments(event)
        let verb = try rest.next().string()
        requests = library.requests.count
        answered = nil
        var outcome = "ok"
        do {
            try await perform(verb, &rest)
            let isLate = Self.canBeLate.contains(verb) && rest.has("late")
            try rest.finish()
            let notices = library.takeNotices()
            if isLate { late += notices } else { for notice in notices { await tell(notice) } }
        } catch let error as Malformed {
            throw error
        } catch let refused as Refused {
            outcome = "refused: \(refused.reason)"
        } catch {
            // The app was asked, so there is nothing left to read. A misspelled "override" is.
            try rest.finish()
            outcome = "refused: \(name(of: error))"
        }
        if engine == nil { late = [] }

        await engine?.finishWork()
        // A cut in access ends a job that stands still, and what is left of it has to be over as well.
        if let engine, !engine.copies.records.contains(where: \.isRunning) { await endJobs() }
        return await step(after: event, outcome)
    }

    /// Ends the run, with whatever is still open in it.
    public func end() async {
        await kill()
        world.removeTemporaryFiles()
    }

    /// The app hears of a change in Photos and works it through. Two notices at once could reach the analysis in
    /// either order, so each has its turn.
    private func tell(_ notice: LibraryNotice) async {
        await engine?.libraryChanged(notice)
        await engine?.finishWork()
    }

    private func launch() async throws {
        let engine = try await ReviewEngine(world.parts(for: script.scenario, off: script.off))
        await engine.start()
        await engine.finishWork()
        self.engine = engine
    }

    /// The app is gone. Its code cannot know that, so whatever it had under way runs to its end here, with a disk that
    /// takes no more writes and a prompt that deletes nothing. After that nothing of it is left to run.
    private func kill() async {
        world.cutOffDisk()
        for prompt in prompts + silent {
            prompt.pause.goOn(.dontAllow)
            _ = await prompt.confirmation.result
        }
        for job in jobs {
            job.pause.goOn(false)
            _ = await job.work.result
        }
        await engine?.stop()
        await engine?.finishWork()
        engine = nil
        (prompts, silent, jobs, late) = ([], [], [], [])
        world.cutOffDisk(false)
        _ = library.takeNotices()
    }

    // MARK: Requests

    private func confirm() async throws {
        let pause = Pause<PromptChoice>()
        library.onPrompt { _ in await pause.wait() ?? .dontAllow }
        let queue = try app.queue, list = review?.id ?? UUID()
        let (confirmation, isAsked) = await pause.start { await queue.confirm(list, sharedLibraryTicked: true) }
        if isAsked {
            prompts.append(Prompt(pause: pause, confirmation: confirmation))
        } else {
            try await take(confirmation.value)
        }
    }

    /// Answers the oldest request. It can still be up after a cut in access or another library has closed it for the
    /// app.
    private func answer(_ choice: PromptChoice?) async throws {
        guard !prompts.isEmpty else { throw Refused("nothingIsAsked") }
        let prompt = prompts.removeFirst()
        guard let choice else { return silent.append(prompt) }
        prompt.pause.goOn(choice)
        try await take(prompt.confirmation.value)
    }

    /// Does what the final review does with the answer.
    private func take(_ confirmation: Confirmation) async throws {
        switch confirmation {
        case .notSent(let refusal): throw Refused(name(of: refusal))
        case .answered(let summary, _): answered = summary
        case .settledEarlier: try await app.enterForeground()
        }
    }

    // MARK: Copy jobs

    /// What the user asks the copy maker for.
    private struct Order {
        let original: ItemID
        let kind: CopyKind
        let isOverridden: Bool

        init(_ rest: inout Arguments) throws {
            original = try rest.id()
            kind = try rest.next().word(of: ["1080": .video1080, "own": .videoOwnSize, "still": .still])
            isOverridden = rest.has("override")
        }
    }

    private func runJob(_ order: Order, _ trouble: Trouble = .none) async throws {
        world.meet(trouble)
        defer { world.meet(.none) }
        _ = try await app.copies.make(order.kind, of: order.original, overriding: order.isOverridden)
    }

    /// Runs a job up to the middle of its export.
    private func beginJob(_ order: Order) async throws {
        let pause = Pause<Bool>(), copies = try app.copies
        world.meet(.pause(pause))
        defer { world.meet(.none) }
        let (work, isExporting) = await pause.start {
            try await copies.make(order.kind, of: order.original, overriding: order.isOverridden)
        }
        if isExporting { jobs.append(Job(pause: pause, work: work)) } else { _ = try await work.value }
    }

    private func endJobs() async {
        for job in jobs {
            job.pause.goOn(true)
            _ = await job.work.result
        }
        jobs = []
    }

    // MARK: How things stand

    private func step(after event: [JSON]?, _ outcome: String) async -> Step {
        var step = Step(event: event, outcome: outcome, library: library.entries.keys.sorted())
        guard let engine else { return step }
        let queue = engine.queue.updates.value, records = engine.copies.records
        let inView = library.items(Set(library.identifiers()))

        var app = Step.App()
        app.sent = library.requests.count > requests ? library.requests.last : nil
        app.decisions = queue.decisions.mapValues {
            Step.Decision(isGroupDecision: $0.isGroupDecision, restsOn: $0.restsOn?.item, stale: $0.stale)
        }
        app.locked = inView.mapValues { queue.locks.on($0).sorted() }.filter { !$0.value.isEmpty }
        app.groups = queue.groups.map {
            Step.Group(
                members: $0.members, keeper: $0.keeper, isChosen: $0.keeperWasChosen, isReviewed: $0.isReviewed,
                isBurst: $0.isBurst)
        }
        app.list = review.flatMap { $0.id == queue.openReview ? $0.items : nil }
        app.unresolved = queue.unresolved?.items
        app.job = records.first(where: \.isRunning)?.original
        for copy in inView.values where copy.fileName.flatMap({ CopyName($0) }) != nil {
            app.copies[copy.id] = standing(of: copy, among: inView, queue.pairs, records)
        }

        let notices = engine.status.value.app.notices
        app.report = answered.map(Step.Report.init)
        for notice in notices {
            switch notice {
            case .attemptSettled(let summary):
                app.report = Step.Report(summary)
                app.notices.append(.attemptSettled)
            case .keptItemMissing(_, _, _, let missing): app.notices.append(.keptItemMissing(missing))
            case .copyMayBeSaved: app.notices.append(.copyMayBeSaved)
            case .libraryReplaced: app.notices.append(.libraryReplaced)
            }
            // The user has read it. So whatever is there after the next event is new.
            await engine.dismiss(notice)
        }
        step.app = app
        return step
    }

    /// The pairs are those the app knows. How a copy stands goes by its record and by what the library shows now.
    private func standing(
        of copy: LibraryItem, among items: [ItemID: LibraryItem], _ pairs: CopyPairs, _ records: [CopyRecord]
    ) -> Step.Copy {
        let originals = pairs.originals(of: copy.id).filter { items[$0] != nil }.sorted()
        guard !originals.isEmpty else { return Step.Copy(originals: [], standing: nil) }
        let record = records.first { $0.pairedCopy == copy.id }
        guard let record, let original = items[record.original] else {
            return Step.Copy(originals: originals, standing: .notChecked)
        }
        return Step.Copy(
            originals: originals, standing: record.standing(original: ItemState(original), copy: ItemState(copy)))
    }
}

extension Step.Report {
    fileprivate init(_ summary: AttemptSummary) {
        self.init(
            outcome: summary.outcome, removed: summary.removed, present: summary.present,
            notCheckable: summary.notCheckable, missingSupports: summary.missingSupports)
    }
}

/// The name of a refusal and of the reason in it, without the items it is about.
private func name(of refusal: Any) -> String {
    guard case (let label?, let reason)? = Mirror(reflecting: refusal).children.first else { return "\(refusal)" }
    return Mirror(reflecting: reason).displayStyle == .enum ? "\(label), \(name(of: reason))" : label
}

extension Arguments {
    /// The protections the user overrides: every one there is, when the event says so.
    fileprivate mutating func overridden() -> Set<Protection> { has("override") ? Set(Protection.allCases) : [] }
}
