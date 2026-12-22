import AVFoundation
import LookTwiceCore
import LookTwiceFake
import LookTwicePhotos
import Testing

@testable import LookTwice

extension OnFixtures {
    /// The app's own copy maker on the real library, with both of its checks. What it saves stays there.
    @Suite struct Copies {
        private let photos = Fixtures.photos

        /// What a copy is made of. Each has something that not every other one has, and that a copy must keep.
        enum Subject: String, CaseIterable, CustomTestStringConvertible {
            case livePhoto = "Live Photo"
            case livePhotoWithDepth = "Live Photo with depth"
            case video
            case hdr = "HDR video"
            case fast = "video with more than 30 frames a second"
            case spatialSound = "video with more than one sound track"
            case edited = "edited video"
            case inICloud = "video that is only in iCloud"

            var testDescription: String { rawValue }

            func isOne(_ item: LibraryItem) async -> Bool {
                guard item.media == .video else {
                    guard item.isLive else { return false }
                    return self == (item.traits.contains(.depth) ? .livePhotoWithDepth : .livePhoto)
                }
                let facts = try? await MediaExporter().facts(of: item.id)
                return switch self {
                case .livePhoto, .livePhotoWithDepth: false
                case .video:
                    facts?.dynamicRange == .standard && (facts?.frameRate ?? 99) < 31 && !item.isEdited
                case .hdr: facts.map { $0.dynamicRange != .standard } ?? false
                case .fast: (facts?.frameRate ?? 0) > 31
                case .spatialSound: (facts?.audioChannels.count ?? 0) > 1
                case .edited: item.isEdited
                case .inICloud: facts == nil
                }
            }
        }

        @Test(arguments: Subject.allCases)
        func everyCopyTheAppOffersKeepsWhatItHasTo(of subject: Subject) async throws {
            let engine = try await engine()
            guard let (original, offer) = try await find(subject, in: engine) else {
                try Test.cancel("The app offers a copy of no \(subject.rawValue) here.")
            }
            if original.media == .video { try needsHEVC() }
            var report = [original.fileName ?? ""]
            var copies: [ItemID] = []
            for kind in offer.kinds {
                let before = Set(photos.identifiers())
                let record = try await engine.copies.make(kind, of: original.id, overriding: offer.needsOverride)
                let added = Set(photos.identifiers()).subtracting(before)
                if record.end == .failed([.notSmaller]) {
                    #expect(added.isEmpty)
                    report.append("\(kind.rawValue): not smaller than the original, so it was not saved")
                    continue
                }
                guard record.end == nil, record.check == .passed, let id = record.copy, let file = record.file else {
                    Issue.record("\(kind.rawValue) of \(report[0]): \(await outcome(of: record))")
                    continue
                }
                #expect(added == [id])
                #expect(photos.items([original.id])[original.id] == original, "A copy job changes nothing.")

                let copy = try #require(photos.items([id])[id])
                #expect(copy.fileName == name(for: original, kind))
                let checked = FileDigest(length: file.length, digest: file.digest)
                #expect(try await PhotoKitFiles().digest(of: id) == checked)
                if kind == .still {
                    #expect(!copy.isLive)
                    #expect(try await PhotoKitFiles().stillDigest(of: original.id).digest == file.digest)
                }
                report.append("\(kind.rawValue): \(record.originalLength ?? 0) bytes became \(file.length)")
                let (from, to) = (await rows(original), await rows(copy))
                report += zip(from, to).map { "    \($0.0): \($0.1) -> \($1.1)" }
                copies.append(id)
            }
            Attachment.record(TestRun.report("Copies of a \(subject.rawValue)", report), named: "copies.txt")
            #expect(!copies.isEmpty, "No copy came out, so nothing was checked. Try a video that takes more room.")

            // As after the app was deleted and installed again.
            let later = try await self.engine()
            for copy in copies {
                #expect(later.queue.updates.value.pairs.originals(of: copy).contains(original.id))
                if !original.isEdited { #expect(try await later.copies.checkAgain(copy).check == .passed) }
            }
        }

        /// The drawn videos are so small that the app can only make them larger.
        @Test func aCopyThatIsNotSmallerIsNotSaved() async throws {
            try needsHEVC()
            guard let original = Fixtures.item(from: "waves") else { try Test.cancel("This needs fixture-waves.mov.") }
            let before = Set(photos.identifiers())
            let record = try await engine().copies.make(.video1080, of: original.id)
            #expect(record.end == .failed([.notSmaller]))
            #expect(Set(photos.identifiers()) == before)
        }

        /// By then the save request has begun and gets no file. Apple does not say what Photos makes of that, so the
        /// report says it.
        @Test func aCopyTheJournalCannotNameIsNotSaved() async throws {
            let journal = MemoryJournal()
            let engine = try await engine(saver: SaverWithoutAJournal(journal: journal), journal: journal)
            let original = try Kind.live.find()
            let before = Set(photos.identifiers())
            let record = try await engine.copies.make(.still, of: original.id)
            #expect(record.end == .failed([.journalWriteFailed]))
            #expect(record.copy == nil)
            // Long enough for an item that would come late.
            try await Task.sleep(for: .seconds(3))
            let after = Set(photos.identifiers())
            #expect(after == before)
            let result = "items before: \(before.count), after: \(after.count)"
            Attachment.record(TestRun.report("A save request without a file", [result]), named: "no-file.txt")
        }

        /// The app learns of a change in two ways: while it runs, and from the history of Photos when it did not.
        @Test func aSavedCopyArrivesAsANoticeAndInTheHistory() async throws {
            let original = try Kind.live.find()
            let known = Set(photos.identifiers())
            let token = try #require(photos.historyToken())
            let notices = photos.notices()
            let arrival = Task { () -> LibraryNotice? in
                for await notice in notices where !notice.touched.isSubset(of: known) { return notice }
                return nil
            }
            let copy = try #require(try await engine().copies.make(.still, of: original.id).copy)
            let limit = Task {
                try await Task.sleep(for: .seconds(60))
                arrival.cancel()
            }
            let notice = try #require(await arrival.value, "No notice came within a minute.")
            limit.cancel()
            #expect(notice.isComplete)
            #expect(notice.touched.contains(copy))
            #expect(notice.kinds[copy] == nil, "It was added, not changed.")

            let history = try photos.history(since: token)
            #expect(history.touched.contains(copy))
            let item = try #require(photos.items([copy])[copy])
            #expect(photos.items(history.touched)[copy] == item)
            #expect(photos.items(capturedNear: Set([item.capturedAt].compactMap { $0 })).contains(item))
        }

        // MARK: Help

        /// Not every simulator can write what the app makes its video copies of.
        private func needsHEVC() throws {
            guard AVAssetExportSession.allExportPresets().contains(AVAssetExportPresetHEVC1920x1080) else {
                try Test.cancel("Nothing here can write HEVC.")
            }
        }

        /// The app's engine on the real library, with copy jobs switched on. It keeps nothing on disk, so it knows only
        /// what the library itself says.
        private func engine(
            saver: any CopySaver = PhotoKitCopySaver(), journal: MemoryJournal = MemoryJournal()
        ) async throws -> ReviewEngine {
            var gates = Gates()
            gates.copyJobs = true
            let engine = try await ReviewEngine(
                ReviewEngine.Parts(
                    library: PhotoKitLibrary(), deleter: nil, saver: saver, exporter: MediaExporter(),
                    files: PhotoKitFiles(), analyzer: VisionAnalyzer(), store: MemoryStore(),
                    attemptJournal: MemoryJournal(), copyJournal: journal, gates: gates,
                    workspace: .temporaryDirectory.appending(component: UUID().uuidString)))
            await engine.start()
            return engine
        }

        /// The largest one, which leaves most room for a smaller copy.
        private func find(_ subject: Subject, in engine: ReviewEngine) async throws -> (LibraryItem, CopyOffer)? {
            var found: [(item: LibraryItem, offer: CopyOffer, length: Int64)] = []
            for item in Fixtures.items() where await subject.isOne(item) {
                let offer = try await engine.copies.offer(for: item.id)
                guard !offer.kinds.isEmpty else { continue }
                found.append((item, offer, (try? await PhotoKitFiles().trackLength(of: item.id)) ?? 0))
            }
            return found.max { $0.length < $1.length }.map { ($0.item, $0.offer) }
        }

        private func name(for original: LibraryItem, _ kind: CopyKind) -> String? {
            let name = original.fileName ?? ""
            let ext = kind.isVideo ? "mov" : (name as NSString).pathExtension.lowercased()
            return CopyName.make(original: name, isEdited: original.isEdited, extension: ext)
        }

        /// What an item has of everything a copy has to keep.
        private func rows(_ item: LibraryItem) async -> [(String, String)] {
            let placement = PhotoKitCopySaver().placements(of: [item.id])[item.id]
            let albums = (placement?.albums ?? []).map { $0.title + ($0.acceptsAdditions ? "" : " (closed)") }
            var rows = [
                ("date", item.capturedAt?.formatted(.iso8601) ?? "none"),
                ("place", placement?.place.map { "\($0.latitude), \($0.longitude)" } ?? "none"),
                ("favorite", "\(item.isFavorite)"), ("albums", albums.sorted().joined(separator: ", ")),
                ("file name", item.fileName ?? "none"), ("pixels", "\(item.pixelWidth) x \(item.pixelHeight)"),
                ("HDR photo, depth", "\(item.traits.contains(.hdr)), \(item.traits.contains(.depth))"),
            ]
            if item.media == .video, let facts = try? await MediaExporter().facts(of: item.id) {
                rows += [
                    ("duration", "\(facts.duration) s"), ("frames a second", "\(facts.frameRate)"),
                    ("dynamic range", facts.dynamicRange.rawValue), ("HEVC", "\(facts.isHEVC)"),
                    ("channels of each sound track", "\(facts.audioChannels)"),
                    ("camera", facts.cameraTags.map { "\($0.key) \($0.value)" }.sorted().joined(separator: ", ")),
                ]
            }
            return rows
        }

        /// A job says only that its export failed. Tried by itself, the export says why.
        private func outcome(of record: CopyRecord) async -> String {
            if case .failed(let faults)? = record.check { return "saved, and the library check found \(faults)" }
            guard record.end == .failed([.exportFailed]) else {
                return "ended with \(record.end.map { "\($0)" } ?? "none")"
            }
            let file = URL.temporaryDirectory.appending(component: "\(UUID()).\(record.kind.isVideo ? "mov" : "heic")")
            defer { try? FileManager.default.removeItem(at: file) }
            do {
                try await MediaExporter().write(record.kind, of: record.original, to: file) { _ in }
                return "the export failed in the job, and works by itself"
            } catch {
                return "the export failed: \(error)"
            }
        }
    }
}

/// The disk is full for as long as Photos runs the save request.
private struct SaverWithoutAJournal: CopySaver {
    let journal: MemoryJournal

    func save(_ copy: CopyToSave, willSave: @escaping @Sendable (ItemID) throws -> Void) async -> SaveAnswer {
        await PhotoKitCopySaver().save(copy) { [journal] id in
            journal.fail()
            defer { journal.fail(false) }
            try willSave(id)
        }
    }

    func placements(of items: Set<ItemID>) -> [ItemID: Placement] { PhotoKitCopySaver().placements(of: items) }
}
