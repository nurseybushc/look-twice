import AppIntents
import LookTwiceCore
import LookTwiceFake
import Testing

@testable import LookTwice

/// The ways in from outside the app. Each opens its screen, and nothing else is different afterwards.
@Suite(.timeLimit(.minutes(5))) struct LinksAndShortcutsTests {
    /// Every link there is while the gates are closed. The widget has three of them. No two neighbors open the same
    /// screen, so each has to do it by itself.
    private let links: [(link: String, place: Place, path: [Step])] = [
        ("looktwice://settings", .settings, []),
        ("looktwice://home", .home, []),
        ("looktwice://similar", .similar, []),
        ("looktwice://months", .months, []),
        ("looktwice://videos", .videos, []),
        ("looktwice://screenRecordings", .screenRecordings, []),
        ("looktwice://screenshots", .screenshots, []),
        ("looktwice://livePhotos", .livePhotos, []),
        ("looktwice://queue", .queue, []),
        ("looktwice://coverage", .home, [.coverage]),
        // Whatever a link says besides its screen is not heard.
        ("looktwice://queue/confirm", .queue, []),
        ("looktwice://months/2026-05?delete=bench#all", .months, []),
    ]

    /// What nobody outside the app may change, in the user's own library and in the one on screen.
    private struct Kept: Equatable {
        private struct Library: Equatable {
            let queue: QueueState
            let copies: [CopyRecord]
            let items: [ItemID: LibraryItem]
            let requests: [[ItemID]]
        }

        private let libraries: [Library]

        init(_ model: AppModel) throws {
            libraries = try [model.library, model.session].map {
                let session = try #require($0)
                let library = try #require(session.pictures.media as? SampleMedia).library
                return Library(
                    queue: session.engine.queue.updates.value, copies: session.engine.copies.records,
                    items: library.entries.mapValues(\.item), requests: library.requests)
            }
        }
    }

    /// An app that is ready, with a photo in the queue of the library it shows.
    private func app(_ access: PhotosAccess) async throws -> AppModel {
        let model = AppModel(own: .inMemory(access), container: nil)
        await model.start()
        let session = try #require(model.session)
        await session.engine.finishWork()
        await session.delete("bench", from: .months)
        try #require(session.engine.queue.updates.value.decisions["bench"] != nil)
        return model
    }

    private func open(_ link: String, in model: AppModel) async throws {
        await model.open(try #require(URL(string: link)))
    }

    private func openLargest(_ list: LargestItems, in model: AppModel) async throws {
        let shortcut = OpenLargestItems()
        shortcut.list = list
        shortcut.model = model
        _ = try await shortcut.perform()
    }

    // MARK: What each opens

    /// With no access it is the screen of the sample library, as everywhere in the app.
    @Test(arguments: PhotosAccess.allCases)
    func everyLinkOpensItsScreenAndDoesNothingElse(access: PhotosAccess) async throws {
        let model = try await app(access)
        #expect(model.session?.isSample == (access.reach == 0))
        let before = try Kept(model)
        for (link, place, path) in links {
            try await open(link, in: model)
            #expect(model.navigator.place == place, "\(link)")
            #expect(model.navigator.path == path, "\(link)")
        }
        #expect(try Kept(model) == before)
    }

    @Test(arguments: PhotosAccess.allCases)
    func everyShortcutOpensItsScreenAndDoesNothingElse(access: PhotosAccess) async throws {
        let model = try await app(access)
        #expect(model.session?.isSample == (access.reach == 0))
        let before = try Kept(model)

        let months = OpenMonths()
        months.model = model
        _ = try await months.perform()
        #expect(model.navigator.place == .months)

        let queue = OpenDeleteQueue()
        queue.model = model
        _ = try await queue.perform()
        #expect(model.navigator.place == .queue)

        for (list, place) in [
            (.videos, .videos), (.screenRecordings, .screenRecordings), (.screenshots, .screenshots),
            (.livePhotos, .livePhotos),
        ] as [(LargestItems, Place)] {
            try await openLargest(list, in: model)
            #expect(model.navigator.place == place)
        }
        #expect(try Kept(model) == before)
    }

    @Test func aBrokenLinkIsIgnored() async throws {
        let model = try await app(.full)
        model.navigator.go(to: .videos, [.item("waves", .videos)])
        let before = try Kept(model)
        for link in [
            "looktwice:", "looktwice://", "looktwice:queue", "looktwice:///queue", "looktwice://Queue",
            "looktwice://queue.app", "looktwice://%71ueue", "looktwice://?place=queue", "looktwice://#queue",
            "looktwice://nowhere", "looktwice://item/bench", "looktwice://delete?item=bench", "looktwice://confirm",
            "looktwice2://queue", "https://queue", "https://looktwice/queue", "file:///queue", "queue",
        ] {
            try await open(link, in: model)
            #expect(model.navigator.place == .videos, "\(link)")
            #expect(model.navigator.path == [.item("waves", .videos)], "\(link)")
        }
        #expect(try Kept(model) == before)
    }

    // MARK: Gates

    @Test func aScreenWhoseGateIsClosedIsNotThere() async throws {
        let model = try await app(.full)
        model.navigator.go(to: .videos)
        try await open("looktwice://utility", in: model)
        try await open("looktwice://copies", in: model)
        // A shortcut can have been made while the gate was open.
        try await openLargest(.utility, in: model)
        #expect(model.navigator.place == .videos)
    }

    @Test func utilityImagesOpenWhileTheirGateIsOpen() async throws {
        let library = FakeLibrary()
        var gates = Gates.allClosed
        gates.utilityList = true
        let parts = ReviewEngine.Parts(
            library: library, deleter: library, saver: library, exporter: FakeExporter(library), files: library,
            analyzer: FakeAnalyzer(), store: MemoryStore(), attemptJournal: MemoryJournal(),
            copyJournal: MemoryJournal(), gates: gates,
            workspace: .temporaryDirectory.appending(component: UUID().uuidString))
        let session = Session(
            engine: try await ReviewEngine(parts), media: SampleMedia(library: library, manifest: try .load()))
        let model = AppModel(own: OwnLibrary { session } askForAccess: {} chooseMore: {}, container: nil)
        try await openLargest(.utility, in: model)
        #expect(model.navigator.place == .utility)
    }

    @Test func aShortcutOffersTheListsOfThisBuild() async throws {
        let gates = Gates(builtIn: Bundle.main.url(forResource: "Gates", withExtension: "json"))
        let always: [LargestItems] = [.videos, .screenRecordings, .screenshots, .livePhotos]
        #expect(try await OfferedLists().results() == always + (gates.utilityList ? [.utility] : []))
    }

    // MARK: When

    @Test func aLinkThatComesFirstWaitsForTheApp() async throws {
        let model = AppModel(own: .inMemory(.full), container: nil)
        async let start: Void = model.start()
        try await open("looktwice://coverage", in: model)
        #expect(model.phase == .ready)
        #expect(model.navigator.path == [.coverage])
        await start
        // The launch screen has seen access go from not known to what it is.
        await model.accessChanged()
        #expect(model.navigator.path == [.coverage])
    }

    @Test func aLinkIsKeptUntilTheAppCanReadItsRecords() async throws {
        let memory = OwnLibrary.inMemory(.full)
        var isReadable = false
        let own = OwnLibrary {
            if !isReadable { throw CocoaError(.fileReadNoPermission) }
            return try await memory.open()
        } askForAccess: {} chooseMore: {}
        let model = AppModel(own: own, container: nil)
        try await open("looktwice://months", in: model)
        #expect(model.phase == .unreadable)
        isReadable = true
        await model.start()
        #expect(model.phase == .ready)
        #expect(model.navigator.place == .months)
    }

    /// A change of access takes the user to Home. A link that comes in the same moment still opens its screen.
    @Test func aLinkRightAfterALossOfAccessOpensTheSampleLibrary() async throws {
        let model = AppModel(own: .inMemory(.full, afterAsking: .declined), container: nil)
        await model.start()
        model.navigator.go(to: .videos)
        await model.askForAccess(sharesLibrary: false)
        while model.access != .declined {
            try Task.checkCancellation()
            await Task.yield()
        }
        try await open("looktwice://months", in: model)
        await model.accessChanged()
        #expect(model.session?.isSample == true)
        #expect(model.navigator.place == .months)
    }

    @Test func anOpenFinalReviewStaysWithItsList() async throws {
        let model = try await app(.full)
        let session = try #require(model.session)
        guard case .opened(let list, let held) = await session.engine.openReview(of: ["bench"]) else {
            Issue.record("The review did not open.")
            return
        }
        let rows = session.engine.index.state.value.rows
        let review = FinalReview(list, held: held, gaps: await .left(by: list.items, in: rows), in: session)
        session.review = review
        let before = try Kept(model)

        for (link, place, _) in links {
            try await open(link, in: model)
            #expect(model.navigator.place == place)
        }
        try await openLargest(.videos, in: model)
        #expect(session.review === review)
        #expect(session.engine.queue.updates.value.openReview == list.id)
        #expect(try Kept(model) == before)
    }
}
