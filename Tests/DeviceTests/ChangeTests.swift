import Foundation
import LookTwiceCore
import LookTwicePhotos
import Synchronization
import Testing

@testable import LookTwice

extension OnADevice {
    /// Changes that only a person can make, because no test may change an item.
    @Suite struct Changes {
        /// A decision outlives a favorite mark and not an edit, so the app has to tell the two apart.
        @Test func onlyAnEditAndARevertCountAsEdits() async throws {
            let library = Fixtures.photos
            let photo = try Fixtures.plainPhotos()[0]
            let token = try #require(library.historyToken())
            let heard = Mutex<[ChangeKind?]>([])
            let listening = Task {
                for await notice in library.notices() where notice.touched.contains(photo.id) {
                    heard.withLock { $0.append(notice.kinds[photo.id]) }
                }
            }
            defer { listening.cancel() }

            var results: [String] = []
            for (step, isEdit) in [
                ("Mark this photo as a favorite", false), ("Move its date by a day", false),
                ("Edit it, with any filter", true), ("Revert it to the original", true),
            ] {
                let before = ItemState(try #require(library.items([photo.id])[photo.id]))
                heard.withLock { $0 = [] }
                try await Person.does("\(step) in Photos. Then come back here.", to: photo)
                for _ in 0..<60 where heard.withLock({ $0.isEmpty }) { try await Task.sleep(for: .seconds(1)) }
                // One change can come as more than one notice.
                try await Task.sleep(for: .seconds(3))
                let kinds = heard.withLock { $0 }
                let after = ItemState(try #require(library.items([photo.id])[photo.id]))
                #expect(!kinds.isEmpty, "\(step): Photos said nothing.")
                #expect(kinds.contains { before.contentChanged(by: after, kind: $0) } == isEdit, "\(step)")
                let said = kinds.map { $0?.rawValue ?? "nothing about its kind" }
                results.append("\(step): \(said.formatted(.list(type: .and)))")
            }
            #expect(try library.history(since: token).touched.contains(photo.id))
            Attachment.record(TestRun.report("Changes made in Photos", results), named: "changes.txt")
        }

        /// The person edits it once the file is written and before the app checks it.
        @Test func anOriginalEditedDuringItsCopyJobFailsTheCopy() async throws {
            let original = try Fixtures.all("unedited Live Photo") { $0.isLive && !$0.isEdited }[0]
            var gates = Gates()
            gates.copyJobs = true
            let exporter = HeldExporter {
                _ = await Person.says(
                    "Edit this photo in Photos, with any filter. Then come back here.", ["Continue"], about: original)
            }
            let engine = try await ReviewEngine.onThisDevice(gates, exporter: exporter)
            let record = try await engine.copies.make(.still, of: original.id)
            guard case .failed(let faults) = record.check, let copy = record.copy else {
                Issue.record("The job ended with \(record).")
                return
            }
            #expect(faults.contains(.originalChanged))
            await #expect(throws: DecisionRefusal.notAReplacement(.failed)) {
                try await engine.queue.deleteOriginal(replacedBy: copy, overriding: Set(Protection.allCases))
            }
            let found = faults.map { "\($0)" }.joined(separator: ", ")
            Attachment.record(
                TestRun.report("An original edited during its copy job", ["the copy was saved and failed: \(found)"]),
                named: "edited-original.txt")
        }
    }
}

/// The app's exporter, which waits for somebody once it has written its file.
private struct HeldExporter: CopyExporter {
    private let exporter = MediaExporter()
    let hold: @Sendable () async -> Void

    init(until hold: @escaping @Sendable () async -> Void) { self.hold = hold }

    func write(
        _ kind: CopyKind, of original: ItemID, to file: URL,
        progress: @escaping @Sendable (CopyProgress.Step) -> Void
    ) async throws {
        try await exporter.write(kind, of: original, to: file, progress: progress)
        await hold()
    }

    func facts(of item: ItemID) async throws(ItemFileError) -> MediaFacts { try await exporter.facts(of: item) }
    func facts(ofFile file: URL) async throws -> MediaFacts { try await exporter.facts(ofFile: file) }
    func digest(ofFile file: URL) async throws -> FileDigest { try await exporter.digest(ofFile: file) }
}
