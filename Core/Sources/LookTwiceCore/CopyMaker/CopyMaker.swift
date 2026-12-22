import Foundation
import Synchronization

/// Makes smaller copies, one at a time.
///
/// It can add an item to the library and nothing else: it holds no way to delete or edit one, and it
/// never queues one. Each step is in the copy journal before the next begins, so a job killed anywhere
/// can be settled from the journal alone.
public actor CopyMaker {
    /// The job that is running, for the Copy screen.
    public nonisolated let progress = Broadcast<CopyProgress?>(nil)
    /// Every job on record, oldest first, for `CopyListEntry.all`.
    public nonisolated var records: [CopyRecord] { journal.records }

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
    /// A job since the last settling saved a copy that could not be checked, because access was cut.
    private var leftUnchecked = false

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
        var facts: Result<MediaFacts, ItemFileError>?
        if item.media == .video {
            // In a task of its own: a read that was cut off would pass for a file that cannot be read.
            facts = await Task {
                do throws(ItemFileError) {
                    return .success(try await exporter.facts(of: id))
                } catch {
                    return .failure(error)
                }
            }.value
        }
        return CopyOffer(
            item, facts: facts, albums: saver.placements(of: [id])[id]?.albums ?? [],
            locks: queue.updates.value.locks.on(item))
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
        let earlier = journal.records.filter { $0.original == original && $0.kind == kind && cameToNothing($0) }
        journal.drop(Set(earlier.map(\.id)))
        report(record, .preparing)

        // A task of its own, so that settling the job can stop it too.
        let work = Task { await run(record) }
        running = work
        await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
        if running == work { running = nil }

        // A job that a cut in access settled can end late, while the next one is at work.
        if running == nil {
            clearWorkspace()
            progress.send(nil)
        }
        let done = journal[record.id] ?? record
        await queue.copyChanged(done)
        return done
    }

    private func run(_ record: CopyRecord) async {
        guard let item = library.items([record.original])[record.original] else {
            return end(record, .failed([.originalUnavailable]))
        }
        guard let planned = fileName(for: item, record) else { return end(record, .failed([.fileName])) }
        let length = record.originalLength ?? SizeProvider.size(of: item).bytes
        if let free = freeSpace(), free < length + StartingValues.spareSpace {
            return end(record, .failed([.noSpace]))
        }

        // Photos goes by the extension, so the file on disk needs the one the copy will have.
        let file = workspace.appending(component: record.id.uuidString)
            .appendingPathExtension((planned as NSString).pathExtension)
        do {
            try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
            try await export(record, file)
        } catch {
            if Task.isCancelled { return end(record, .cancelled) }
            // Only the library can say that the original is gone. Photos may give nothing for one that is there.
            return end(record, .failed([isInView(record.original) ? CopyFault(error) : .originalUnavailable]))
        }

        report(record, .checking)
        let checked = await check(file, of: record)
        // A read that was cut off, or whose original is gone, says nothing about the copy.
        if Task.isCancelled { return end(record, .cancelled) }
        guard let original = library.items([record.original])[record.original] else {
            return end(record, .failed([.originalUnavailable]))
        }
        guard checked.faults.isEmpty, let digest = checked.digest else { return end(record, .failed(checked.faults)) }
        // The name says whether the copy can show an edit, and the original may have been edited since the start.
        guard let name = fileName(for: original, record) else { return end(record, .failed([.fileName])) }
        do {
            try journal.advance(record.id) {
                $0.file = CopyRecord.CheckedFile(name: name, length: digest.length, digest: digest.digest)
                $0.originalLength = checked.originalLength
            }
        } catch {
            return end(record, .failed([.journalWriteFailed]))
        }

        report(record, .saving)
        guard hasFullAccess else { return end(record, .interrupted) }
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
        case .noSpace, .failed:
            // Believe the library, not the error: if the item is there, it was saved.
            guard let copy = journal[record.id]?.copy, !hasFullAccess || isInView(copy) else {
                return end(record, .failed([answer == .noSpace ? .noSpace : .saveFailed]))
            }
        }
        report(record, .verifying)
        // The copy is saved, so cancelling comes too late, and must not cut its check short.
        await Task {
            await checkSaved(record.id)
            // Photos may have touched the new item while its file was read.
            await rereadIfTouched(record.id)
        }.value
    }

    private func clearWorkspace() { try? FileManager.default.removeItem(at: workspace) }

    /// The marked name that ties the copy to its original. (Copy rule 7)
    private func fileName(for original: LibraryItem, _ record: CopyRecord) -> String? {
        guard rules.hold(.copyNamesItsOriginal) else { return "copy.\(original.media == .video ? "mov" : "heic")" }
        let mayShowEdit = (journal[record.id] ?? record).showsEarlierVersion(of: original)
        return CopyName.make(for: original, mayShowEdit: mayShowEdit)
    }

    private var hasFullAccess: Bool { library.access() == .full || !rules.hold(.oneJobWithFullAccess) }

    private func isInView(_ item: ItemID) -> Bool { library.items([item])[item] != nil }

    /// A job can end while its copy is out of view. Once the copy is back, the job has come to something after all.
    private func cameToNothing(_ record: CopyRecord) -> Bool {
        record.end != nil && record.copy.map(isInView) != true
    }

    /// Writes the file. When work has to pause, or iOS cuts the export short, it starts again from the beginning.
    private func export(_ record: CopyRecord, _ file: URL) async throws {
        // Photos may report a download once more after its request was cancelled.
        let isOver = Mutex(false)
        defer { isOver.withLock { $0 = true } }
        while true {
            try await conditions.waitUntilAllowed()
            try? FileManager.default.removeItem(at: file)
            let finished = try await withThrowingTaskGroup(of: Bool.self) { group in
                group.addTask { [self] in
                    do {
                        try await exporter.write(record.kind, of: record.original, to: file) { step in
                            isOver.withLock { if !$0 { self.report(record, step) } }
                        }
                        return true
                    } catch is ExportInterrupted {
                        // iOS can end the export before it says why work has to pause.
                        try await Task.sleep(for: .seconds(1))
                        return false
                    }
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
            guard let still = try? await files.stillDigest(of: record.original) else {
                return ([.originalUnread], digest, whole)
            }
            return (still == digest ? [] : [.stillBytes], digest, whole)
        }
        // Without a length for the original, nothing shows that the copy is smaller. The tracks of what the export read
        // give one even when another of the original's files is only in iCloud.
        guard let original = try? await exporter.facts(of: record.original), let length = whole ?? original.trackLength
        else { return ([.originalUnread], digest, whole) }
        guard let copy = try? await exporter.facts(ofFile: file) else { return ([.exportFailed], digest, whole) }
        var faults = FidelityCheck.video(record.kind, original: original, copy: copy)
        if !FidelityCheck.isSmallEnough(digest.length, original: length) { faults.append(.notSmaller) }
        return (faults, digest, length)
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

    /// A job that was settled while it waited for Photos has nothing more to say. The next one may be at work.
    private nonisolated func report(_ record: CopyRecord, _ step: CopyProgress.Step) {
        if journal[record.id]?.isRunning == true { progress.send(CopyProgress(record, step)) }
    }

    // MARK: The library check

    /// Compares the saved copy with its original and with the file that was checked.
    private func checkSaved(_ id: UUID) async {
        guard let record = journal[id], record.isRunning, let copyID = record.copy, let file = record.file
        else { return }
        let content = try? await content(of: copyID)
        // The job may have been settled while the file was read.
        guard journal[id]?.isRunning == true else { return }
        let items = library.items([record.original, copyID])
        let placements = saver.placements(of: [record.original, copyID])
        // Below full access an item can be out of view, and both lists of albums are empty, which passes for equal.
        guard hasFullAccess else { return checkWithoutAlbums(record, copyID) }
        // A result holds only while both halves are in view. Without one the queue drops this record next.
        guard let copy = items[copyID], let original = items[record.original] else {
            return end(record, .interrupted)
        }

        var faults = FidelityCheck.saved(copy, named: file.name, of: original, placements: placements)
        let isAnother = content != nil && content?.digest != FileDigest(length: file.length, digest: file.digest)
        if isAnother || copy.isEdited { faults.append(.content) }
        if (journal[id] ?? record).showsEarlierVersion(of: original) { faults.append(.originalChanged) }
        journal.note(id) {
            // A file that cannot be read now may be the right one.
            $0.check = !faults.isEmpty ? .failed(faults) : content == nil ? .unread : .passed
            $0.copyState = content?.state
        }
        #if RuleSwitches
        await breakOnPurpose(id, copyID)
        #endif
    }

    /// The digest of a saved item's file, or nil when Photos holds it as more than one, as it does after an edit. The
    /// state is the one from before the read, so an item touched during the read no longer has it.
    private func content(of id: ItemID) async throws(ItemFileError) -> (digest: FileDigest?, state: ItemState) {
        guard let item = library.items([id])[id] else { throw .unavailable }
        do { return (try await files.digest(of: id), ItemState(item)) } catch {
            guard error == .notOneFile else { throw error }
            return (nil, ItemState(item))
        }
    }

    #if RuleSwitches
    /// What a copy maker without copy rules 1 and 3 would do: queue items on its own.
    private func breakOnPurpose(_ id: UUID, _ copy: ItemID) async {
        if !rules.hold(.copyOnlyAdds), journal[id]?.check == .passed {
            _ = try? await queue.deleteOriginal(replacedBy: copy, overriding: Set(Protection.allCases))
        }
        if !rules.hold(.savedCopiesStay), case .failed = journal[id]?.check {
            _ = try? await queue.delete(copy, from: .copies, overriding: Set(Protection.allCases))
        }
    }
    #endif

    // MARK: Settling

    /// Settles a job that was cut short, from the journal and from what the library shows now. It runs at
    /// launch and after every access change. It never removes a library item.
    /// - Returns: whether a copy may have been saved that the app cannot check.
    @discardableResult
    public func settle() async -> Bool {
        running?.cancel()
        clearWorkspace()
        progress.send(nil)
        for record in journal.records where record.isRunning {
            if let copyID = record.copy {
                if library.access() != .full {
                    checkWithoutAlbums(record, copyID)
                } else if !isInView(copyID) {
                    // The save never committed, or the copy is out of view.
                    end(record, .interrupted)
                } else {
                    await checkSaved(record.id)
                }
            } else {
                // The identifier is written before a save commits, so nothing was saved.
                end(record, .interrupted)
            }
            await queue.copyChanged(journal[record.id] ?? record)
        }
        journal.compact()
        defer { leftUnchecked = false }
        return leftUnchecked
    }

    /// Whether settling will leave a copy unchecked, so the user can be told before the job is off the journal.
    var willLeaveUnchecked: Bool {
        leftUnchecked || (library.access() != .full && journal.records.contains { $0.isRunning && $0.copy != nil })
    }

    /// Below full access albums are hidden, so no copy can pass here. It fails on what can be seen, or it
    /// is not checkable: the record goes, and the pair is known from the copy's file name alone.
    private func checkWithoutAlbums(_ record: CopyRecord, _ copyID: ItemID) {
        leftUnchecked = true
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
        for record in journal.records { await rereadIfTouched(record.id) }
    }

    private func rereadIfTouched(_ id: UUID) async {
        guard let record = journal[id], let copyID = record.pairedCopy, let file = record.file else { return }
        let items = library.items([record.original, copyID])
        guard let copy = items[copyID], let original = items[record.original],
            record.standing(original: ItemState(original), copy: ItemState(copy)) == .awaitingDigest,
            // What cannot be read now is not known, so the copy goes on waiting.
            let content = try? await content(of: copyID),
            // The file is read once more for a later touch, and that read may have ended already.
            library.items([copyID])[copyID]?.modifiedAt == content.state.modifiedAt
        else { return }
        journal.note(id) {
            if content.digest == FileDigest(length: file.length, digest: file.digest) {
                $0.copyState = content.state
                $0.copyChangedAt = nil
            } else {
                $0.copyChangedAt = content.state
            }
        }
        await queue.copyChanged(record)
    }

    // MARK: Check again

    /// Runs every check on a pair without a result: one that was rebuilt from a file name, or one whose copy could not
    /// be checked after the save. Passing counts as passing both. Nothing is downloaded for it.
    @discardableResult
    public func checkAgain(_ copyID: ItemID) async throws(CheckAgainRefusal) -> CopyRecord {
        guard gates.copyJobs else { throw .switchedOff }
        guard library.access() == .full else { throw .needsFullAccess }
        let unchecked = try uncheckedRecord(ofCopy: copyID)
        guard let seen = library.items([copyID])[copyID], let name = unchecked?.file?.name ?? seen.fileName else {
            throw .unavailable
        }
        // An original without a capture date cannot be looked up by it, but the index knows the pair.
        let known = library.items(queue.updates.value.pairs.originals(of: copyID))
        let sameDate = library.items(capturedNear: Set([seen.capturedAt].compactMap { $0 }))
        let named = CopyPairs(namedIn: sameDate + known.values + [seen]).originals(of: copyID)
        let originals = library.items(unchecked.map { [$0.original] } ?? named)
        guard let (originalID, before) = originals.first else { throw .noOriginal }
        if let refusal = CheckAgainRefusal(name, seen.traits, originals: originals.values.map(ItemState.init)) {
            throw refusal
        }

        let isOwnSize = (seen.pixelWidth, seen.pixelHeight) == (before.pixelWidth, before.pixelHeight)
        let kind: CopyKind = seen.media == .photo ? .still : isOwnSize ? .videoOwnSize : .video1080
        var record = CopyRecord(
            id: unchecked?.id ?? UUID(), original: originalID, kind: kind, startedAt: now(),
            originalState: ItemState(before))
        record.copy = copyID
        // An edited copy is held as more than one file, so there is none to compare.
        if seen.isEdited { return try await finish(record, with: [.content], ItemState(seen)) }

        let content: (digest: FileDigest?, state: ItemState)
        var whole: Int64?
        var faults: [CopyFault] = []
        do {
            content = try await self.content(of: copyID)
            whole = await length(of: originalID, measuring: true)
            if kind.isVideo {
                let from = try await exporter.facts(of: originalID), to = try await exporter.facts(of: copyID)
                faults = FidelityCheck.video(kind, original: from, copy: to)
                whole = whole ?? from.trackLength
            } else if try await files.stillDigest(of: originalID) != content.digest {
                faults = [.stillBytes]
            }
        } catch {
            throw error == .notOnDevice ? .notOnDevice : .unreadable
        }
        guard let digest = content.digest else { return try await finish(record, with: [.content], content.state) }
        // The journal knows which file was saved. A name does not.
        if let file = unchecked?.file, digest != FileDigest(length: file.length, digest: file.digest) {
            faults.append(.content)
        }
        if kind.isVideo {
            guard let whole else { throw .unreadable }
            if !FidelityCheck.isSmallEnough(digest.length, original: whole) { faults.append(.notSmaller) }
        }

        // The reads above took time, so the two are compared as they are now.
        let items = library.items([originalID, copyID])
        guard let copy = items[copyID] else { throw .unavailable }
        guard let original = items[originalID] else { throw .noOriginal }
        guard ItemState(original) == ItemState(before), ItemState(copy) == content.state, !copy.isEdited else {
            throw .changedMeanwhile
        }
        let placements = saver.placements(of: [originalID, copyID])
        guard library.access() == .full else { throw .needsFullAccess }
        faults += FidelityCheck.saved(copy, named: name, of: original, placements: placements)

        record.originalLength = whole
        record.file = CopyRecord.CheckedFile(name: name, length: digest.length, digest: digest.digest)
        return try await finish(record, with: faults, content.state)
    }

    /// Writes down how Check again came out.
    private func finish(_ checked: CopyRecord, with faults: [CopyFault], _ copyState: ItemState) async
        throws(CheckAgainRefusal) -> CopyRecord
    {
        var record = checked
        record.copyState = copyState
        record.check = faults.isEmpty ? .passed : .failed(faults)
        // The check took time, and the same pair may have been checked twice at once.
        if let copy = record.copy { _ = try uncheckedRecord(ofCopy: copy) }
        do { try journal.begin(record) } catch { throw .journalFailed }
        await queue.copyChanged(record)
        return record
    }

    /// The record that a check of this copy takes the place of. nil when the pair is known from the name alone.
    private func uncheckedRecord(ofCopy copy: ItemID) throws(CheckAgainRefusal) -> CopyRecord? {
        let record = journal.record(ofCopy: copy)
        if let record, record.check != .unread, record.end == nil { throw .alreadyChecked }
        return record
    }

    /// Takes a job that came to nothing off the list.
    public func dismiss(_ id: UUID) {
        if let record = journal[id], cameToNothing(record) { journal.drop([id]) }
    }
}

/// Where the running job is.
public struct CopyProgress: Hashable, Sendable {
    public enum Step: Hashable, Sendable {
        case preparing
        /// iOS brings the original from iCloud. 0 to 1.
        case downloading(Double)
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
    /// It only carries the name of a copy. This app makes videos and stills.
    case livePhoto
    /// Its name fits more than one item.
    case ambiguous
    case madeFromEdited
    case originalEdited
    /// One of the two files is only in iCloud, and a check never downloads.
    case notOnDevice
    case unreadable
    case changedMeanwhile
    case journalFailed

    /// Why a copy with this name cannot be compared with the items it may have been made from. nil when it can.
    init?(_ name: String, _ traits: LibraryItem.Traits, originals: [ItemState]) {
        if traits.contains(.live) {
            self = .livePhoto
        } else if originals.count > 1 {
            self = .ambiguous
        } else if CopyName(name)?.madeFromEdited != false {
            self = .madeFromEdited
        } else if originals.contains(where: \.isEdited) {
            self = .originalEdited
        } else {
            return nil
        }
    }
}

extension CopyFault {
    /// Why no file was written.
    fileprivate init(_ error: any Error) {
        self =
            switch error as? ItemFileError {
            case .notOnDevice: .notDownloaded
            case .noSpace: .noSpace
            case .logOrRAW: .logOrRAW
            case .unreadable: .unreadable
            case .unavailable, .notOneFile, .failed, nil: .exportFailed
            }
    }
}
