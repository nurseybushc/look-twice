#if DEBUG
import LookTwiceCore
import LookTwicePhotos
import Photos
import Synchronization
import UIKit
#if REAL_DELETES
import PhotosDeleteAdapter
#endif

/// What the tests on a real library ask of the app. Only a debug build has it, and there it does nothing by itself.
nonisolated enum TestRun {
    private static let environment = ProcessInfo.processInfo.environment

    // MARK: Whose library

    /// Why a test may not change this library, in one sentence. nil when every item in it is a fixture.
    ///
    /// A fixture is known by its file name. It starts with `fixture-`, or the person who runs the tests has named it,
    /// and a copy the app made of a fixture is one too. A new simulator starts with six photos of its own.
    static func objection(
        access: PhotosAccess, isMac: Bool, isSimulator: Bool, alsoFixtures: Set<String> = [],
        names: @autoclosure () -> some Sequence<String?>
    ) -> String? {
        if isMac { return "This is a Mac, and its Photos library is somebody's own." }
        guard access == .full else { return "Without full Photos access nobody can tell whose library this is." }
        let tolerated = isSimulator ? 6 : 0
        let others = names().lazy.filter { name in
            guard let name else { return true }
            let original = CopyName(name)?.original ?? name
            return !original.hasPrefix("fixture-") && !alsoFixtures.contains(original)
        }
        // Enough names to correct a list by, and never those of a whole library.
        let some = Array(others.prefix(tolerated + 20))
        guard some.count > tolerated else { return nil }
        let list = some.map { $0 ?? "an item without a file name" }.joined(separator: ", ")
        return "This library holds more than fixtures: \(list)."
    }

    /// The same for the library in front of this app.
    static func objection() -> String? {
        let device = ProcessInfo.processInfo
        #if targetEnvironment(simulator)
        let isSimulator = true
        #else
        let isSimulator = false
        #endif
        let named = environment["FIXTURES"]?.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        return objection(
            access: .current, isMac: device.isiOSAppOnMac || device.isMacCatalystApp, isSimulator: isSimulator,
            alsoFixtures: Set(named ?? []), names: fileNames())
    }

    /// Hidden items too, because a test must not touch them either.
    private static func fileNames() -> some Sequence<String?> {
        let options = PHFetchOptions()
        options.includeHiddenAssets = true
        options.includeAllBurstAssets = true
        let everything = PHAsset.fetchAssets(with: options)
        return (0..<everything.count).lazy.map { index in
            PHAssetResource.assetResources(for: everything.object(at: index))
                .first { $0.type == .photo || $0.type == .video }?.originalFilename
        }
    }

    // MARK: Copy jobs

    /// How far a copy job gets. A test names one of these in the environment.
    enum CopyJobs: String {
        /// To its end. This is for the launch after a kill, and to look at copies on a device.
        case whole
        /// To this moment, and there it ends with its process.
        case exporting, beforeSave, beforeIdentifier, afterIdentifier, afterSave, beforeCheck
    }

    static let copyJobs = environment["LOOK_TWICE_COPY_JOBS"].flatMap(CopyJobs.init)

    /// Ends the process the way iOS does, with no time to tidy up. Another thread may be the one that takes the signal,
    /// so this one stops here. Otherwise a job goes on for a moment, which can be enough to save its copy.
    static func die() -> Never {
        kill(getpid(), SIGKILL)
        while true { pause() }
    }

    /// Switches copy jobs on for a test, and has them die if it asks for that.
    ///
    /// The gate for copy jobs stays as it is. This takes a debug build, a variable that nothing but a test or Xcode can
    /// set, and a library with nothing but fixtures in it.
    static func prepare(_ parts: inout ReviewEngine.Parts) async {
        guard let copyJobs else { return }
        if let objection = objection() { return await show { objection } }
        parts.gates.copyJobs = true
        #if targetEnvironment(simulator)
        // A simulator can report no free space at all.
        parts.freeSpace = { nil }
        #endif
        let mortal = MortalParts(copyJobs, exporter: parts.exporter, saver: parts.saver, files: parts.files)
        (parts.exporter, parts.saver, parts.files) = (mortal, mortal, mortal)
        let (library, workspace) = (parts.library, parts.workspace)
        await show {
            let names = library.items(Set(library.identifiers())).values.map(\.fileName)
            let copies = names.count { $0.flatMap(CopyName.init) != nil }
            let left = FileManager.default.subpaths(atPath: workspace.path)?.count ?? 0
            return "\(names.count) items, \(copies) of them copies, \(left) temporary files"
        }
    }

    @MainActor private static var window: UIWindow?

    /// One line of plain facts for a test that looks from outside. It has a window of its own that takes no touches, so
    /// no screen has to know of it.
    @MainActor private static func show(_ facts: @escaping () -> String) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first else { return }
        let label = FactsLabel(facts)
        let window = UIWindow(windowScene: scene)
        // As small as its line, or a test would find it in front of everything it wants to tap.
        window.frame = label.frame
        window.windowLevel = .alert
        window.isUserInteractionEnabled = false
        let screen = UIViewController()
        screen.view.addSubview(label)
        window.rootViewController = screen
        window.isHidden = false
        self.window = window
    }

    // MARK: On a device

    /// The app's own deleter, or nil while the gate for real deletes is closed.
    static var deleter: (any PhotoDeleter)? {
        #if REAL_DELETES
        PhotoKitDeleter()
        #else
        nil
        #endif
    }

    /// Which model this is, such as `iPhone17,1`.
    static var device: String {
        if let model = environment["SIMULATOR_MODEL_IDENTIFIER"] { return "simulator, \(model)" }
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }

    static var iOS: String {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
    }

    /// What a person copies into a gate's file, in the words that file uses.
    static func report(_ test: String, _ results: [String]) -> String {
        let commit = environment["COMMIT"].map { "commit \($0)" } ?? "a commit nobody named"
        return """
            test: \(test), on \(commit)
            device: \(device)
            iOS: \(iOS)
            date: \(Date.now.formatted(.iso8601.year().month().day()))
            result:
            \(results.joined(separator: "\n"))

            """
    }
}

/// The app's own parts of a copy job. They end the process when the job comes to the moment that a test has named.
private final nonisolated class MortalParts: CopyExporter, CopySaver, ItemFiles {
    private let moment: TestRun.CopyJobs
    private let exporter: any CopyExporter
    private let saver: any CopySaver
    private let files: any ItemFiles
    private let hasSaved = Mutex(false)

    init(_ moment: TestRun.CopyJobs, exporter: any CopyExporter, saver: any CopySaver, files: any ItemFiles) {
        self.moment = moment
        self.exporter = exporter
        self.saver = saver
        self.files = files
    }

    /// Nothing of the job runs after its moment: no `defer`, no write that was still to come.
    private func comes(_ moment: TestRun.CopyJobs) { if moment == self.moment { TestRun.die() } }

    func write(
        _ kind: CopyKind, of original: ItemID, to file: URL,
        progress: @escaping @Sendable (CopyProgress.Step) -> Void
    ) async throws {
        try await exporter.write(kind, of: original, to: file) { [self] step in
            // Not before there is something on disk for the next launch to remove.
            let folder = file.deletingLastPathComponent()
            if FileManager.default.subpaths(atPath: folder.path)?.isEmpty == false { comes(.exporting) }
            progress(step)
        }
        comes(.exporting)
    }

    func save(_ copy: CopyToSave, willSave: @escaping @Sendable (ItemID) throws -> Void) async -> SaveAnswer {
        comes(.beforeSave)
        let answer = await saver.save(copy) { [self] id in
            comes(.beforeIdentifier)
            try willSave(id)
            comes(.afterIdentifier)
        }
        if answer == .saved {
            comes(.afterSave)
            hasSaved.withLock { $0 = true }
        }
        return answer
    }

    /// The check begins with the copy's file. Copies of earlier jobs are read at launch too, so only a save counts.
    func digest(of item: ItemID) async throws(ItemFileError) -> FileDigest {
        if hasSaved.withLock({ $0 }) { comes(.beforeCheck) }
        return try await files.digest(of: item)
    }

    func facts(of item: ItemID) async throws(ItemFileError) -> MediaFacts { try await exporter.facts(of: item) }
    func facts(ofFile file: URL) async throws -> MediaFacts { try await exporter.facts(ofFile: file) }
    func digest(ofFile file: URL) async throws -> FileDigest { try await exporter.digest(ofFile: file) }
    func placements(of items: Set<ItemID>) -> [ItemID: Placement] { saver.placements(of: items) }
    func stillDigest(of livePhoto: ItemID) async throws(ItemFileError) -> FileDigest {
        try await files.stillDigest(of: livePhoto)
    }
    func measuredLength(of item: ItemID) async throws(ItemFileError) -> Int64 {
        try await files.measuredLength(of: item)
    }
    func trackLength(of video: ItemID) async throws(ItemFileError) -> Int64? {
        try await files.trackLength(of: video)
    }
}

/// Works its text out whenever somebody reads it.
private final class FactsLabel: UILabel {
    private let facts: () -> String

    init(_ facts: @escaping () -> String) {
        self.facts = facts
        super.init(frame: CGRect(x: 0, y: 0, width: 400, height: 12))
        font = .systemFont(ofSize: 9)
        text = facts()
        accessibilityIdentifier = "facts"
    }

    required init?(coder: NSCoder) { nil }

    override var accessibilityLabel: String? {
        get { facts() }
        set {}
    }
}
#endif
