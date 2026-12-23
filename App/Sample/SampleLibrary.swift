import LookTwiceCore
import LookTwiceFake
import SwiftUI

/// The library the tour runs on. Its photos are bundled with the app, and nothing done to them reaches
/// Photos.
enum SampleLibrary {
    static func open() async throws -> Session { try await fill(FakeLibrary(), asking: SamplePrompt()) }

    /// - Parameter prompt: nil when the library stands in for the user's own in a test.
    fileprivate static func fill(_ library: FakeLibrary, asking prompt: SamplePrompt?) async throws -> Session {
        let manifest = try SampleManifest.load()
        let analyzer = FakeAnalyzer()
        for item in manifest.items {
            let entry = try await item.entry()
            library.add(entry.item, content: entry.content, placement: entry.placement)
            if let look = item.look { analyzer.set(look: look, for: item.id) }
            analyzer.set(item.scores, for: item.id)
        }

        let smaller = manifest.items.reduce(into: [:]) { $0[$1.id] = $1.smaller }
        let exporter = FakeExporter(library)
        exporter.onWrite {
            $0.pace = .seconds(4)
            $0.content = { kind, original in
                guard kind.isVideo, let file = smaller[original.id] else { return nil }
                return (try? Bundle.main.sample(file)).flatMap { try? Data(contentsOf: $0) }
            }
        }

        if let prompt { library.onPrompt { await prompt.ask($0.count) } }
        let parts = ReviewEngine.Parts(
            library: library, deleter: library, saver: library, exporter: exporter, files: library, analyzer: analyzer,
            store: MemoryStore(), attemptJournal: MemoryJournal(), copyJournal: MemoryJournal(),
            gates: gates(for: manifest),
            workspace: FileManager.default.temporaryDirectory.appending(component: UUID().uuidString))
        return Session(
            engine: try await ReviewEngine(parts), media: SampleMedia(library: library, manifest: manifest),
            samplePrompt: prompt)
    }

    /// The tour offers what the app offers. A debug run can open every gate for the sample library, and for
    /// no other, so that a screen can be built and tested before its feature is switched on.
    static func gates(for manifest: SampleManifest) -> Gates {
        #if DEBUG
        if let names = ProcessInfo.processInfo.environment["SAMPLE_GATES"] {
            return manifest.gates(offering: Gates(opening: names))
        }
        #endif
        return manifest.gates(offering: Gates(builtIn: Bundle.main.url(forResource: "Gates", withExtension: "json")))
    }
}

/// Stands in for the question iOS asks before it deletes, so the tour has the same three steps.
@Observable
final class SamplePrompt {
    /// How many photos the question is about, while it is open.
    private(set) var count: Int?
    private var asking: CheckedContinuation<PromptChoice, Never>?

    func ask(_ count: Int) async -> PromptChoice {
        answer(.dontAllow)
        return await withCheckedContinuation {
            asking = $0
            self.count = count
        }
    }

    func answer(_ choice: PromptChoice) {
        count = nil
        asking?.resume(returning: choice)
        asking = nil
    }
}

#if DEBUG
extension OwnLibrary {
    /// The sample photos in the place of the user's own, so that a test can stand at any access level.
    static func inMemory(_ access: PhotosAccess, afterAsking answer: PhotosAccess = .full) -> OwnLibrary {
        let library = FakeLibrary(access: access)
        return OwnLibrary(
            open: { try await SampleLibrary.fill(library, asking: nil) },
            askForAccess: { library.setAccess(answer) },
            chooseMore: { for id in library.entries.keys { library.setSelected(true, id) } })
    }
}

extension Gates {
    /// Opens the gates of these names: `strict standard relaxed faces onlyHere utility raw burst copies`. Which numbers
    /// fit the sample photos, their manifest knows.
    fileprivate init(opening names: String) {
        self.init()
        for name in names.split(separator: " ") {
            if let level = GroupingLevel(rawValue: String(name)) { levels[level] = 0 }
            switch name {
            case "faces": faceBandWidth = 0
            case "onlyHere": onlyHere = true
            case "utility": utilityList = true
            case "raw": rawQueueing = true
            case "burst": burstQueueing = true
            case "copies": copyJobs = true
            default: break
            }
        }
    }
}
#endif
