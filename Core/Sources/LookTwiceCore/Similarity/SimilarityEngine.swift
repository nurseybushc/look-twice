import Foundation

/// Compares photos taken close together and forms the groups.
///
/// A pass works out what is missing and does only that, so a pass after nothing changed looks at no
/// picture. It can be cancelled at any point, and the next one goes on from what it had found.
public actor SimilarityEngine {
    /// What one pass works from.
    public struct Input: Sendable {
        public var rows: [ItemID: AssetRow]
        public var pairs: CopyPairs
        /// nil when no level's gate is open. Bursts are grouped all the same.
        public var level: GroupingLevel?
        /// The groups as the delete queue holds them.
        public var groups: [PhotoGroup]

        public init(rows: [ItemID: AssetRow], pairs: CopyPairs, level: GroupingLevel?, groups: [PhotoGroup]) {
            self.rows = rows
            self.pairs = pairs
            self.level = level
            self.groups = groups
        }
    }

    typealias Report = @Sendable (AnalysisUpdate) async -> Void

    /// Something found out about a photo. It holds while the photo's content stays the same.
    private struct Seen<Value> {
        let value: Value
        let state: ItemState
        func holds(for row: AssetRow) -> Bool { !state.contentChanged(by: row.state, kind: nil) }
    }

    /// How much a pass finds before it saves and reports: requests to Vision, or findings that took none.
    private static let requestsPerReport = 50
    private static let findingsPerReport = 500
    /// How many photos are worked on together, so that Vision always has the next one waiting.
    private static let photosPerStep = 40

    private let analyzer: any ImageAnalyzer
    private let store: any Store
    private let gates: Gates
    private let conditions: any WorkConditions
    private let rules: ContractRules

    private var distances = Distances()
    private var isLoaded = false
    /// Photos read in this launch and not yet analyzed as far as the index knows, or why they could not be.
    private var readings: [ItemID: Seen<AnalysisSkip?>] = [:]
    /// nil for a photo that could not be scored. Scores are never stored.
    private var scores: [ItemID: Seen<ImageScores?>] = [:]
    /// The number of the newest pass. An older one that is still waiting for Vision has to end.
    private var newest = 0

    public init(
        analyzer: any ImageAnalyzer, store: any Store, gates: Gates, conditions: any WorkConditions = AlwaysAllowed(),
        rules: ContractRules = ContractRules()
    ) {
        self.analyzer = analyzer
        self.store = store
        self.gates = gates
        self.conditions = conditions
        self.rules = rules
    }

    /// Brings distances and groups up to date with the index. Cancelling keeps what was found so far.
    public func update(_ input: Input, report: @Sendable (AnalysisUpdate) async -> Void) async {
        guard !Task.isCancelled else { return }
        let pass = begin(input)

        // Whatever needs no look at a picture comes first, so the first list after a change of level holds
        // every group that stays, with the keeper and the mark the user gave it.
        for step in pass.steps {
            note(step.photos.indices, of: step, pass)
            step.isDone = isCompared(step) && rank(step, pass).isEmpty
            if pass.findings.count >= Self.findingsPerReport {
                guard await send(pass, withGroups: false, to: report) else { return }
            }
        }
        guard await send(pass, to: report) else { return }

        for step in pass.takeOpenSteps(of: Self.photosPerStep) {
            guard await compare(step, pass, report) else { return }
            while case let unscored = rank(step, pass), !unscored.isEmpty {
                guard await score(unscored, pass, report) else { return }
            }
        }
        let limits = Limits(pass.steps.flatMap(\.photos), count: distances.items.count)
        distances.keep(where: limits.allow)
        guard await send(pass, to: report) else { return }

        // A photo outside every group is scored for this list only.
        if gates.utilityList {
            let unscored = pass.steps.flatMap(\.photos).compactMap { pass.input.rows[$0.id] }.filter(needsScores)
            guard await score(unscored, pass, report), await send(pass, to: report) else { return }
        }
        let grouped = Set(pass.steps.flatMap(\.listed).flatMap(\.members))
        scores = scores.filter { grouped.contains($0.key) || ($0.value.value == nil && input.rows[$0.key] != nil) }
    }

    /// Whether the store holds every distance. While it does not, the photos they belong to count as waiting.
    public var isSaved: Bool { distances.isSaved }

    /// Erases every distance of an item that is not among these.
    /// - Returns: whether they are off the disk.
    @discardableResult
    public func forget(except items: Set<ItemID>) -> Bool {
        newest += 1
        for item in items { _ = distances.number(item) }
        load()
        let known = distances.items.map(items.contains)
        distances.keep { known[$0] && known[$1] }
        readings = readings.filter { items.contains($0.key) }
        scores = scores.filter { items.contains($0.key) }
        return (try? distances.save(to: store, revision: analyzer.featurePrintRevision)) != nil
    }

    /// Forgets every distance held in memory. The caller has erased the store.
    public func forget() {
        newest += 1
        distances = Distances()
        isLoaded = false
        readings = [:]
        scores = [:]
    }

    // MARK: Starting a pass

    /// What one pass works with, and what it has found and not reported yet.
    private final class Pass {
        let number: Int
        let input: Input
        /// nil when no level is open.
        let threshold: Double?
        /// The groups the pass started from, for a ranking that still holds.
        let earlier: [PhotoGroup.ID: PhotoGroup]
        /// Newest photos first.
        var steps: [Step] = []
        var findings: [ItemID: AnalysisUpdate.Finding] = [:]
        /// Requests to Vision since the last report.
        var requests = 0
        /// The list as the queue has it.
        var reported: Set<PhotoGroup.Edition>

        init(number: Int, _ input: Input, threshold: Double?) {
            self.number = number
            self.input = input
            self.threshold = threshold
            earlier = Dictionary(input.groups.map { ($0.id, $0) }) { first, _ in first }
            reported = Set(input.groups.map(\.edition))
        }

        /// The steps that are not done, put together until each is worth starting.
        func takeOpenSteps(of size: Int) -> [Step] {
            var open: [Step] = []
            for step in steps where !step.isDone {
                if let last = open.last, last.count < size { last.absorb(step) } else { open.append(step) }
            }
            return open
        }
    }

    /// Sorts out which photos take part, drops distances that no longer count, and splits the photos into runs.
    private func begin(_ input: Input) -> Pass {
        newest += 1
        let pass = Pass(number: newest, input, threshold: input.level.flatMap { gates.levels[$0] })
        readings = readings.filter { id, reading in
            input.rows[id].map { reading.value != nil || $0.analysis != .analyzed } ?? false
        }

        var photos: [Step.Photo] = []
        var bursts: [String: [AssetRow]] = [:]
        for row in input.rows.values {
            if let burst = row.burst {
                bursts[burst, default: []].append(row)
            } else if let capturedAt = row.capturedAt, takesPart(row, pass) {
                photos.append(
                    Step.Photo(
                        id: row.id, number: distances.number(row.id),
                        capturedAt: capturedAt.timeIntervalSinceReferenceDate,
                        wasRead: row.analysis == .analyzed || readings[row.id]?.holds(for: row) == true,
                        isNoted: row.analysis == .analyzed))
            }
        }
        photos.sort { ($0.capturedAt, $0.id) < ($1.capturedAt, $1.id) }

        load()
        // A photo that was edited has distances that belong to its old content.
        var counts = Array(repeating: false, count: distances.items.count)
        for photo in photos { counts[photo.number] = photo.wasRead }
        distances.keep { counts[$0] && counts[$1] }

        let limits = Limits(photos, count: distances.items.count)
        for photo in photos {
            if let run = pass.steps.last, let last = run.photos.last,
                photo.capturedAt - last.capturedAt <= StartingValues.neighborWindow
            {
                run.photos.append(photo)
            } else {
                pass.steps.append(Step(photos: [photo]))
            }
        }
        for rows in bursts.values where rows.count > 1 {
            let inOrder = rows.sorted { ($0.capturedAt ?? .distantPast, $0.id) < ($1.capturedAt ?? .distantPast, $1.id) }
            pass.steps.append(Step(bursts: [inOrder]))
        }
        keepList(pass, limits)
        pass.steps.sort { $0.date > $1.date }
        return pass
    }

    /// Whether a photo is compared at all. One that stays out gets the reason.
    private func takesPart(_ row: AssetRow, _ pass: Pass) -> Bool {
        if row.analysis == .notNeeded || row.analysis == .skipped(.excludedType) { return false }
        var skip: AnalysisSkip?
        if rules.hold(.pairNeverBothQueued),
            pass.input.pairs.originals(of: row.id).contains(where: { pass.input.rows[$0] != nil })
        {
            skip = .copyOfItemInView
        } else if let reading = readings[row.id], reading.holds(for: row) {
            // One that failed is tried again once per launch, not in every pass.
            skip = reading.value
        }
        if let skip, row.analysis != .skipped(skip) {
            pass.findings[row.id] = AnalysisUpdate.Finding(analysis: .skipped(skip))
        } else if skip == nil, row.analysis == .skipped(.copyOfItemInView) {
            pass.findings[row.id] = AnalysisUpdate.Finding(analysis: .pending)
        }
        return skip == nil
    }

    /// Hands each step the groups its photos are in now. They stay listed until its new ones are ready.
    private func keepList(_ pass: Pass, _ limits: Limits) {
        var home: [ItemID: Step] = [:]
        for step in pass.steps { for item in step.items { home[item] = step } }
        for group in pass.input.groups {
            let steps = group.members.compactMap { home[$0] }
            guard let first = steps.first, let group = carriedOver(group, pass, limits) else { continue }
            // When a capture date moved, a group's photos are now in more than one run. Those change together.
            for step in steps where step !== first {
                for item in step.items { home[item] = first }
                first.absorb(step)
            }
            first.listed.append(group)
        }
        pass.steps.removeAll { $0.count == 0 }
    }

    /// The group as the list may still show it. One made at another level, threshold or revision stays only
    /// if it holds at the one in use, and is listed under that.
    private func carriedOver(_ group: PhotoGroup, _ pass: Pass, _ limits: Limits) -> PhotoGroup? {
        guard case .lookAlike(let old) = group.kind else { return group }
        guard let level = pass.input.level, let threshold = pass.threshold else { return nil }
        let revision = analyzer.featurePrintRevision
        if old == level, group.threshold == threshold, group.revision == revision { return group }
        let photos = group.members.compactMap(distances.known)
        guard photos.count == group.members.count,
            photos.allSatisfy({ a in
                photos.allSatisfy { b in
                    a == b || limits.allow(a, b) && (distances[a, b] ?? .infinity) < threshold
                }
            })
        else { return nil }
        return PhotoGroup(
            kind: .lookAlike(level), members: group.members, ranking: group.ranking, lostOn: group.lostOn,
            revision: revision, threshold: threshold, basis: group.basis)
    }

    /// A store that cannot be read costs work and nothing else: the distances are measured again.
    private func load() {
        guard !isLoaded else { return }
        isLoaded = (try? distances.load(from: store, revision: analyzer.featurePrintRevision)) != nil
    }

    // MARK: Comparing

    /// Whether a photo has been compared with every neighbor it has.
    private func isCompared(_ place: Int, in step: Step) -> Bool {
        let photo = step.photos[place]
        return photo.wasRead
            && step.neighbors(of: place).allSatisfy {
                $0 == place || distances[photo.number, step.photos[$0].number] != nil
            }
    }

    private func isCompared(_ step: Step) -> Bool { step.photos.indices.allSatisfy { isCompared($0, in: step) } }

    /// A photo not read yet needs its print. One that was read needs it again for a missing distance, but
    /// only to a photo that can be read too: otherwise a photo without a preview would have all of its
    /// neighbors read again at every launch.
    private func needsPrint(_ place: Int, in step: Step) -> Bool {
        let photo = step.photos[place]
        guard photo.print == nil else { return false }
        return !photo.wasRead
            || step.neighbors(of: place).contains {
                $0 != place && step.photos[$0].wasRead && distances[photo.number, step.photos[$0].number] == nil
            }
    }

    /// Notes the photos that have been compared with every neighbor, for the next report.
    private func note(_ places: Range<Int>, of step: Step, _ pass: Pass) {
        for place in places.clamped(to: step.photos.indices)
        where !step.photos[place].isNoted && isCompared(place, in: step) {
            step.photos[place].isNoted = true
            pass.findings[step.photos[place].id, default: AnalysisUpdate.Finding()].analysis = .analyzed
        }
    }

    /// Compares a photo with each neighbor whose print is at hand.
    private func measure(_ place: Int, in step: Step) {
        let photo = step.photos[place]
        guard let print = photo.print else { return }
        for other in step.neighbors(of: place) where other != place {
            guard let print2 = step.photos[other].print, distances[photo.number, step.photos[other].number] == nil
            else { continue }
            // Two photos that cannot be compared are never grouped.
            distances[photo.number, step.photos[other].number] =
                (try? print.distance(to: print2)) ?? .greatestFiniteMagnitude
        }
    }

    /// Reads and compares the photos of a step. One that cannot be read leaves the step, so the others count
    /// their neighbors without it.
    private func compare(_ step: Step, _ pass: Pass, _ report: Report) async -> Bool {
        let reach = StartingValues.neighborLimit
        /// Everything before it has what it needs or is being read.
        var cursor = 0
        var reading: [ItemID: Int] = [:]
        var released = 0

        note(step.photos.indices, of: step, pass)
        return await look(pass, report, request: analyzer.featurePrint) {
            while cursor < step.photos.count {
                defer { cursor += 1 }
                let item = step.photos[cursor].id
                if reading[item] == nil, needsPrint(cursor, in: step) {
                    reading[item] = cursor
                    return item
                }
            }
            return nil
        } take: { item, result in
            let place = reading.removeValue(forKey: item)!
            let state = pass.input.rows[item]!.state
            switch result {
            case .success(let print):
                step.photos[place].print = print
                step.photos[place].wasRead = true
                readings[item] = Seen(value: nil, state: state)
                measure(place, in: step)
            case .failure(let skip):
                step.photos.remove(at: place)
                reading = reading.mapValues { $0 > place ? $0 - 1 : $0 }
                readings[item] = Seen(value: skip, state: state)
                pass.findings[item, default: AnalysisUpdate.Finding()].analysis = .skipped(skip)
                // The photos before it now reach one further.
                for other in max(0, place - reach)..<place { measure(other, in: step) }
            }
            note(place - reach..<place + reach + 1, of: step, pass)

            // Photos that were read long ago may be needed again now.
            cursor = min(cursor, max(0, place - reach))
            while released < min(cursor, reading.values.min() ?? cursor) - reach {
                step.photos[released].print = nil
                released += 1
            }
        }
    }

    // MARK: Ranking

    /// Forms the groups of a step and lists them, once every one of them can be ranked.
    /// - Returns: the photos that have to be scored first.
    private func rank(_ step: Step, _ pass: Pass) -> [AssetRow] {
        var groups = step.bursts.map { (PhotoGroup.Kind.burst($0[0].burst!), $0) }
        if let level = pass.input.level, let threshold = pass.threshold {
            groups += step.grouped(under: threshold, by: distances).map { members in
                (.lookAlike(level), members.map { pass.input.rows[$0]! })
            }
        }

        var unscored: [AssetRow] = []
        var ranked: [PhotoGroup] = []
        for (kind, members) in groups {
            let earlier = pass.earlier[PhotoGroup.ID(members: members.map(\.id))]
            func list(_ ranking: [ItemID], _ lostOn: [ItemID: RankField], _ basis: String?) {
                let isBurst = if case .burst = kind { true } else { false }
                ranked.append(
                    PhotoGroup(
                        kind: kind, members: members.map(\.id), ranking: ranking, lostOn: lostOn,
                        revision: isBurst ? nil : analyzer.featurePrintRevision,
                        threshold: isBurst ? nil : pass.threshold, basis: basis))
            }

            var missing = members.filter(needsScores)
            let areScored = !members.contains(where: couldNotBeScored)
            let basis = KeeperRanking.basis(of: members, areScored: areScored, faceBandWidth: gates.faceBandWidth)
            if missing.isEmpty, let earlier, earlier.basis == basis {
                list(earlier.ranking, earlier.lostOn, basis)
                continue
            }
            if missing.isEmpty, areScored { missing = members.filter { knownScores(of: $0) == nil } }
            if missing.isEmpty {
                let known = members.compactMap { row in knownScores(of: row).map { (row.id, $0) } }
                let ranking = KeeperRanking(
                    of: members, scores: Dictionary(uniqueKeysWithValues: known), faceBandWidth: gates.faceBandWidth)
                list(ranking.ranking, ranking.lostOn, basis)
            } else {
                unscored += missing
            }
        }
        if unscored.isEmpty { step.listed = ranked }
        return unscored
    }

    /// The index drops the face count of a photo whose content changed, so one without needs new scores.
    private func needsScores(_ row: AssetRow) -> Bool {
        row.faceCount == nil && scores[row.id]?.holds(for: row) != true
    }

    private func couldNotBeScored(_ row: AssetRow) -> Bool {
        guard let seen = scores[row.id] else { return false }
        return seen.value == nil && seen.holds(for: row)
    }

    private func knownScores(of row: AssetRow) -> ImageScores? {
        guard let seen = scores[row.id], row.faceCount != nil || seen.holds(for: row) else { return nil }
        return seen.value
    }

    private func score(_ rows: [AssetRow], _ pass: Pass, _ report: Report) async -> Bool {
        var rest = rows.makeIterator()
        return await look(pass, report, request: analyzer.scores) {
            rest.next()?.id
        } take: { item, result in
            let found = try? result.get()
            scores[item] = Seen(value: found, state: pass.input.rows[item]!.state)
            if let found {
                pass.findings[item, default: AnalysisUpdate.Finding()].isUtility = found.isUtility
                pass.findings[item, default: AnalysisUpdate.Finding()].faceCount = found.faces.count
            }
        }
    }

    // MARK: Vision and reports

    /// Asks Vision about one photo after the other, with a small fixed number of requests at once.
    /// - Returns: false when the pass was cancelled or a newer one took over. Then it must not go on.
    private func look<Value: Sendable>(
        _ pass: Pass, _ report: Report, request: @escaping @Sendable (ItemID) async throws(AnalysisSkip) -> Value,
        next: () -> ItemID?, take: (ItemID, Result<Value, AnalysisSkip>) -> Void
    ) async -> Bool {
        await withTaskGroup(of: (ItemID, Result<Value, AnalysisSkip>?).self) { requests in
            var open = 0
            while true {
                while open < StartingValues.analysisWidth, let item = next() {
                    open += 1
                    requests.addTask { [conditions] in
                        while true {
                            guard (try? await conditions.waitUntilAllowed()) != nil else { return (item, nil) }
                            do throws(AnalysisSkip) {
                                return (item, .success(try await request(item)))
                            } catch {
                                // A request that a pause cut off says nothing about the photo.
                                if conditions.allowsWork { return (item, .failure(error)) }
                            }
                        }
                    }
                }
                guard let (item, result) = await requests.next() else { return isCurrent(pass) }
                open -= 1
                guard isCurrent(pass), let result else {
                    requests.cancelAll()
                    return false
                }
                take(item, result)
                pass.requests += 1
                if pass.requests >= Self.requestsPerReport {
                    guard await send(pass, to: report) else {
                        requests.cancelAll()
                        return false
                    }
                }
            }
        }
    }

    private func isCurrent(_ pass: Pass) -> Bool { pass.number == newest && !Task.isCancelled }

    /// Saves the distances found so far, then reports what rests on them.
    /// - Returns: false when the pass must not go on.
    private func send(_ pass: Pass, withGroups: Bool = true, to report: Report) async -> Bool {
        let isSaved = (try? distances.save(to: store, revision: analyzer.featurePrintRevision)) != nil
        var update = AnalysisUpdate(findings: pass.findings)
        pass.findings = [:]
        pass.requests = 0
        if !isSaved {
            // The index takes an analyzed photo's distances for stored, so it is told once they are.
            pass.findings = update.findings.filter { $0.value.analysis == .analyzed }
            for item in pass.findings.keys { update.findings[item] = nil }
        }
        if withGroups {
            let groups = pass.steps.flatMap(\.listed)
            let editions = Set(groups.map(\.edition))
            if editions != pass.reported {
                pass.reported = editions
                update.groups = groups
            }
        }
        if !update.findings.isEmpty || update.groups != nil { await report(update) }
        return isCurrent(pass)
    }
}

extension PhotoGroup {
    /// Tells two versions of a group apart by everything the engine decides. The keeper and the reviewed mark
    /// belong to the queue.
    fileprivate struct Edition: Hashable {
        let id: ID
        let kind: Kind
        let revision: Int?
        let threshold: Double?
        let basis: String?
    }

    fileprivate var edition: Edition {
        Edition(id: id, kind: kind, revision: revision, threshold: threshold, basis: basis)
    }
}
