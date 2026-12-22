import Foundation

/// Makes smaller copies, one at a time.
///
/// It can add an item to the library and nothing else: it holds no way to delete or edit one, and it
/// never queues one. Each step is in the copy journal before the next begins, so a job killed anywhere
/// can be settled from the journal alone.
public actor CopyMaker {
    /// The job that is running, for the Copy screen.
    public nonisolated let progress = Broadcast<CopyProgress?>(nil)

    private let library: any PhotoLibrary
    private let saver: any CopySaver
    private let exporter: any CopyExporter
    private let files: any ItemFiles
    private let journal: CopyJournal
    private let queue: DeleteQueue
    private let gates: Gates
    private let conditions: any WorkConditions
    /// Holds nothing but the temporary file of the running job.
    private let workspace: URL
    private let freeSpace: @Sendable () -> Int64?
    private let rules: ContractRules
    private let now: @Sendable () -> Date
    private var running: Task<Void, Never>?

    public init(
        library: any PhotoLibrary, saver: any CopySaver, exporter: any CopyExporter, files: any ItemFiles,
        journal: CopyJournal, queue: DeleteQueue, gates: Gates, conditions: any WorkConditions = AlwaysAllowed(),
        workspace: URL, freeSpace: @escaping @Sendable () -> Int64? = { nil }, rules: ContractRules = ContractRules(),
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.library = library
        self.saver = saver
        self.exporter = exporter
        self.files = files
        self.journal = journal
        self.queue = queue
        self.gates = gates
        self.conditions = conditions
        self.workspace = workspace
        self.freeSpace = freeSpace
        self.rules = rules
        self.now = now
    }

    // MARK: Offering

    /// What could be done with an item. Reads its file if that is on the device, and never downloads.
    public func offer(for id: ItemID) async throws(CopyRefusal) -> CopyOffer {
        guard gates.copyJobs else { throw .switchedOff }
        guard library.access() == .full || !rules.hold(.oneJobWithFullAccess) else { throw .needsFullAccess }
        guard let item = library.items([id])[id] else { throw .unavailable }
        return CopyOffer(
            item, facts: item.media == .video ? await exporter.facts(of: id) : nil,
            albums: saver.placements(of: [id])[id]?.albums ?? [], locks: queue.updates.value.locks.on(item))
    }

    // MARK: Making a copy

    /// Runs one job from start to end. Cancelling the task cancels the job, up to the moment it is saved.
    /// - Parameter overriding: the user knows that the copy makes the video's edits permanent.
    public func make(_ kind: CopyKind, of original: ItemID, overriding: Bool = false) async throws(CopyRefusal)
        -> CopyRecord
    {
        guard try await offer(for: original).kinds.contains(kind) else { throw .notOffered }
        let record = try await queue.beginCopy(
            of: original, as: kind, originalLength: await length(of: original), overriding: overriding)
        // Running a job again takes the place of the attempt that came to nothing.
        journal.drop(
            Set(journal.records.filter { $0.end != nil && $0.original == original && $0.kind == kind }.map(\.id)))
        report(record, .preparing)

        // A task of its own, so that settling the job can stop it too.
        let work = Task { await run(record) }
        running = work
        await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        if running == work { running = nil }

        clearWorkspace()
        progress.send(nil)
        await queue.copyChanged(journal[record.id] ?? record)
        return journal[record.id] ?? record
    }

    private func run(_ record: CopyRecord) async {
        guard let item = library.items([record.original])[record.original] else {
            return end(record, .failed([.originalUnavailable]))
        }
        guard let name = fileName(for: item) else { return end(record, .failed([.fileName])) }
        if let free = freeSpace(), free < (record.originalLength ?? 0) + StartingValues.spareSpace {
            return end(record, .failed([.noSpace]))
        }

        // Photos goes by the extension, so the file on disk needs the one the copy will have.
        let file = workspace.appending(component: record.id.uuidString)
            .appendingPathExtension((name as NSString).pathExtension)
        do {
            try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
            try await export(record, file)
        } catch {
            return end(record, Task.isCancelled ? .cancelled : .failed([.exportFailed]))
        }

        report(record, .checking)
        let checked = await check(file, of: record)
        guard checked.faults.isEmpty, let digest = checked.digest else { return end(record, .failed(checked.faults)) }
        if Task.isCancelled { return end(record, .cancelled) }
        do {
            try journal.advance(record.id) {
                $0.file = CopyRecord.CheckedFile(name: name, length: digest.length, digest: digest.digest)
                $0.originalLength = checked.originalLength
            }
        } catch {
            return end(record, .failed([.journalWriteFailed]))
        }

        report(record, .saving)
        let copy = CopyToSave(original: record.original, kind: record.kind, file: file, fileName: name)
        let answer = await saver.save(copy) { [journal, rules] id in
            // This runs inside the change request. The identifier is on disk before the save commits, and
            // if it cannot be written the request is given no file. (Copy rule 2)
            do {
                try journal.advance(record.id) { $0.copy = id }
            } catch {
                if rules.hold(.journaledBeforeSaved) { throw error }
            }
        }
        switch answer {
        case .saved: break
        case .originalUnavailable: return end(record, .failed([.originalUnavailable]))
        case .journalWriteFailed: return end(record, .failed([.journalWriteFailed]))
        case .failed:
            // Believe the library, not the error: if the item is there, it was saved.
            guard let copy = journal[record.id]?.copy, library.items([copy])[copy] != nil else {
                return end(record, .failed([.saveFailed]))
            }
        }
        report(record, .verifying)
        await checkSaved(record.id)
    }

    private func clearWorkspace() { try? FileManager.default.removeItem(at: workspace) }

    /// The marked name that ties the copy to its original. (Copy rule 7)
    private func fileName(for item: LibraryItem) -> String? {
        rules.hold(.copyNamesItsOriginal) ? CopyName.make(for: item) : "copy.\(item.media == .video ? "mov" : "heic")"
    }

    /// Writes the file. When work has to pause, the export stops, and starts again from the beginning.
    private func export(_ record: CopyRecord, _ file: URL) async throws {
        while true {
            try await conditions.waitUntilAllowed()
            try? FileManager.default.removeItem(at: file)
            let finished = try await withThrowingTaskGroup(of: Bool.self) { group in
                group.addTask { [exporter, progress] in
                    try await exporter.write(record.kind, of: record.original, to: file) {
                        progress.send(CopyProgress(record, .exporting($0)))
                    }
                    return true
                }
                group.addTask { [conditions] in
                    for await allowed in conditions.updates() where !allowed { return false }
                    // Nothing more to wait for, so leave the outcome to the export.
                    try await Task.sleep(for: .seconds(100_000_000))
                    return false
                }
                defer { group.cancelAll() }
                return try await group.next() ?? false
            }
            if finished { return }
        }
    }

    private func check(_ file: URL, of record: CopyRecord) async
        -> (faults: [CopyFault], digest: FileDigest?, originalLength: Int64?)
    {
        guard let digest = try? await exporter.digest(ofFile: file) else { return ([.exportFailed], nil, nil) }
        // Making the copy may have brought the original onto the device, so this can know more than before.
        let whole = await length(of: record.original, measuring: true)
        guard record.kind.isVideo else {
            let still = try? await files.stillDigest(of: record.original)
            return (still == digest ? [] : [.stillBytes], digest, whole)
        }
        guard let original = await exporter.facts(of: record.original),
            let copy = try? await exporter.facts(ofFile: file)
        else { return ([.exportFailed], digest, whole) }
        var faults = FidelityCheck.video(record.kind, original: original, copy: copy)
        // Without a length for the original, nothing shows that the copy is smaller.
        if !(whole.map { FidelityCheck.isSmallEnough(digest.length, original: $0) } ?? false) { faults.append(.notSmaller) }
        return (faults, digest, whole)
    }

    /// The bytes of the whole original: what iOS reports, else what the app can read on the device. A track
    /// size leaves out part of the file, so it can only make the check for a smaller copy stricter.
    /// - Parameter measuring: read the whole file if that is what it takes.
    private func length(of id: ItemID, measuring: Bool = false) async -> Int64? {
        guard let item = library.items([id])[id] else { return nil }
        let reported = item.files.compactMap(\.byteCount)
        if !reported.isEmpty, reported.count == item.files.count { return reported.reduce(0, +) }
        if measuring, let measured = try? await files.measuredLength(of: id) { return measured }
        return item.media == .video ? (try? await files.trackLength(of: id)) ?? nil : nil
    }

    private func end(_ record: CopyRecord, _ end: CopyRecord.End) {
        journal.note(record.id) { if $0.isRunning { $0.end = end } }
    }

    private func report(_ record: CopyRecord, _ step: CopyProgress.Step) {
        progress.send(CopyProgress(record, step))
    }

    // MARK: The library check

    /// Compares the saved copy with its original and with the file that was checked.
    private func checkSaved(_ id: UUID) async {
        guard let record = journal[id], record.isRunning, let copyID = record.copy, let file = record.file else { return }
        let content = await content(of: copyID)
        let items = library.items([record.original, copyID])
        // A result holds only while both halves are in view, so without one there is nothing to record.
        guard let copy = items[copyID] else { return end(record, .interrupted) }
        guard let original = items[record.original] else { return journal.drop([id]) }

        var faults = FidelityCheck.saved(
            copy, named: file.name, of: original, placements: saver.placements(of: [original.id, copyID]))
        if content?.digest != FileDigest(length: file.length, digest: file.digest)
            || content?.state != ItemState(copy) || copy.isEdited
        {
            faults.append(.content)
        }
        if (journal[id] ?? record).originalMovedOn
            || (journal[id] ?? record).originalState.contentChanged(by: ItemState(original), kind: nil)
        {
            faults.append(.originalChanged)
        }
        journal.note(id) {
            guard $0.isRunning else { return }
            $0.check = faults.isEmpty ? .passed : .failed(faults)
            $0.copyState = ItemState(copy)
        }
        await breakOnPurpose(id, copyID)
    }

    /// The digest of a saved item's file, with the item's state while it was read.
    private func content(of id: ItemID) async -> (digest: FileDigest, state: ItemState)? {
        guard let before = library.items([id])[id], let digest = try? await files.digest(of: id),
            let after = library.items([id])[id], before.modifiedAt == after.modifiedAt
        else { return nil }
        return (digest, ItemState(after))
    }

    /// What a copy maker without copy rules 1 and 3 would do: queue items on its own.
    private func breakOnPurpose(_ id: UUID, _ copy: ItemID) async {
        if !rules.hold(.copyOnlyAdds), journal[id]?.check == .passed {
            _ = try? await queue.deleteOriginal(replacedBy: copy, overriding: true)
        }
        if !rules.hold(.savedCopiesStay), case .failed = journal[id]?.check {
            _ = try? await queue.delete(copy, from: .copies, overriding: true)
        }
    }

    // MARK: Settling

    /// Settles a job that was cut short, from the journal and from what the library shows now. It runs at
    /// launch and after every access change. It never removes a library item.
    /// - Returns: whether a copy may have been saved that the app cannot see.
    public func settle() async -> Bool {
        running?.cancel()
        clearWorkspace()
        progress.send(nil)
        var mayBeSaved = false
        for record in journal.records where record.isRunning {
            if let copyID = record.copy {
                if library.access() == .full {
                    // With no such item, the save never committed.
                    if library.items([copyID])[copyID] == nil { end(record, .interrupted) } else { await checkSaved(record.id) }
                } else {
                    mayBeSaved = true
                    checkWithoutAlbums(record, copyID)
                }
            } else {
                // The identifier is written before a save commits, so nothing was saved.
                end(record, .interrupted)
            }
            await queue.copyChanged(journal[record.id] ?? record)
        }
        journal.compact()
        return mayBeSaved
    }

    /// Below full access albums are hidden, so no copy can pass here. It fails on what can be seen, or it
    /// is not checkable: the record goes, and the pair is known from the copy's file name alone.
    private func checkWithoutAlbums(_ record: CopyRecord, _ copyID: ItemID) {
        let items = library.items([record.original, copyID])
        if let copy = items[copyID], let original = items[record.original], let file = record.file {
            let faults = FidelityCheck.saved(
                copy, named: file.name, of: original, placements: saver.placements(of: [original.id, copyID]),
                albums: false)
            if !faults.isEmpty {
                journal.note(record.id) {
                    $0.check = .failed(faults)
                    $0.copyState = ItemState(copy)
                }
                return
            }
        }
        journal.drop([record.id])
    }

    // MARK: Following saved copies

    /// Reads a copy's file again when its modification date has moved. Until then the copy is no
    /// replacement, and afterwards it is one only if the file still has the checked digest.
    public func rereadTouchedCopies() async {
        for record in journal.records where record.check == .passed {
            guard let copyID = record.pairedCopy, let file = record.file else { continue }
            let items = library.items([record.original, copyID])
            guard let copy = items[copyID], let original = items[record.original],
                record.standing(original: ItemState(original), copy: ItemState(copy)) == .awaitingDigest
            else { continue }
            let digest: FileDigest?
            do { digest = try await files.digest(of: copyID) } catch {
                // Not on this device means not known, so the copy goes on waiting.
                guard error == .notOneFile else { continue }
                digest = nil
            }
            guard let after = library.items([copyID])[copyID], after.modifiedAt == copy.modifiedAt else { continue }
            journal.note(record.id) {
                if digest == FileDigest(length: file.length, digest: file.digest) {
                    $0.copyState = ItemState(after)
                    $0.copyChangedAt = nil
                } else {
                    $0.copyChangedAt = ItemState(after)
                }
            }
            await queue.copyChanged(record)
        }
    }

    // MARK: Check again

    /// Runs every check on a pair that was rebuilt from a file name. Passing counts as passing both.
    /// Nothing is downloaded for it.
    @discardableResult
    public func checkAgain(_ copyID: ItemID) async throws(CheckAgainRefusal) -> CopyRecord {
        guard gates.copyJobs else { throw .switchedOff }
        guard library.access() == .full else { throw .needsFullAccess }
        guard journal.record(ofCopy: copyID) == nil else { throw .alreadyChecked }
        guard let seen = library.items([copyID])[copyID], let name = seen.fileName else { throw .unavailable }
        let sameDate = library.items(capturedNear: Set([seen.capturedAt].compactMap { $0 }))
        let originals = CopyPairs(namedIn: sameDate + [seen]).originals(of: copyID)
        guard let originalID = originals.first else { throw .noOriginal }
        guard originals.count == 1 else { throw .ambiguous }
        guard CopyName(name)?.madeFromEdited == false else { throw .madeFromEdited }
        guard let before = library.items([originalID])[originalID] else { throw .noOriginal }
        guard !before.isEdited else { throw .originalEdited }

        guard let content = await content(of: copyID) else { throw .notOnDevice }
        let whole = await length(of: originalID, measuring: true)
        let kind: CopyKind
        var faults: [CopyFault] = []
        if seen.media == .video {
            kind = (seen.pixelWidth, seen.pixelHeight) == (before.pixelWidth, before.pixelHeight) ? .videoOwnSize : .video1080
            guard let from = await exporter.facts(of: originalID), let to = await exporter.facts(of: copyID), let whole else {
                throw .notOnDevice
            }
            faults = FidelityCheck.video(kind, original: from, copy: to)
            if !FidelityCheck.isSmallEnough(content.digest.length, original: whole) { faults.append(.notSmaller) }
        } else {
            kind = .still
            guard let still = try? await files.stillDigest(of: originalID) else { throw .notOnDevice }
            if still != content.digest { faults.append(.stillBytes) }
        }

        // The reads above took time, so the two are compared as they are now.
        let items = library.items([originalID, copyID])
        guard let original = items[originalID], let copy = items[copyID] else { throw .unavailable }
        guard ItemState(original) == ItemState(before), ItemState(copy) == content.state else { throw .changedMeanwhile }
        faults += FidelityCheck.saved(
            copy, named: name, of: original, placements: saver.placements(of: [originalID, copyID]))
        if copy.isEdited { faults.append(.content) }

        var record = CopyRecord(
            id: UUID(), original: originalID, kind: kind, startedAt: now(), originalState: ItemState(original),
            originalLength: whole)
        record.file = CopyRecord.CheckedFile(name: name, length: content.digest.length, digest: content.digest.digest)
        record.copy = copyID
        record.copyState = ItemState(copy)
        record.check = faults.isEmpty ? .passed : .failed(faults)
        do { try journal.begin(record) } catch { throw .journalFailed }
        await queue.copyChanged(record)
        return record
    }

    /// Takes a job that ended with nothing saved off the list.
    public func dismiss(_ id: UUID) {
        if journal[id]?.end != nil { journal.drop([id]) }
    }
}

/// Where the running job is.
public struct CopyProgress: Hashable, Sendable {
    public enum Step: Hashable, Sendable {
        case preparing
        /// 0 to 1.
        case exporting(Double)
        case checking, saving, verifying
    }

    public let job: UUID
    public let original: ItemID
    public let kind: CopyKind
    public let step: Step

    init(_ record: CopyRecord, _ step: Step) {
        job = record.id
        original = record.original
        kind = record.kind
        self.step = step
    }
}

/// Why a pair cannot be checked again.
public enum CheckAgainRefusal: Error, Hashable, Sendable {
    case switchedOff
    case needsFullAccess
    case alreadyChecked
    case unavailable
    /// Nothing in view has the file its name gives.
    case noOriginal
    /// Its name fits more than one item.
    case ambiguous
    case madeFromEdited
    case originalEdited
    /// One of the two files is only in iCloud, and a check never downloads.
    case notOnDevice
    case changedMeanwhile
    case journalFailed
}
