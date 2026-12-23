import LookTwiceCore
import LookTwiceFake
import Testing

@testable import LookTwice

/// The user's own library and the sample library, and going from one to the other.
@Suite(.timeLimit(.minutes(5))) struct TwoLibrariesTests {
    /// Losing access is noticed by the launch screen, and the app can come to the foreground in the same moment. Two
    /// sample libraries would lose what the user did in the first.
    @Test func thereIsOneSampleLibrary() async throws {
        let model = AppModel(own: .inMemory(.full, afterAsking: .declined), container: nil)
        await model.start()
        await model.askForAccess(sharesLibrary: false)
        try await until { model.access == .declined }
        async let changed: Void = model.accessChanged()
        async let foreground: Void = model.enterForeground()
        async let tour: Void = model.tour(false)
        // Looks at every turn, because a second library would take the place of the first soon after it.
        while model.session == nil, !Task.isCancelled { await Task.yield() }
        let sample = try #require(model.session)
        await sample.delete("bench", from: .months)

        _ = await (changed, foreground, tour)
        #expect(model.session === sample)
        #expect(model.session?.engine.queue.updates.value.decisions["bench"] != nil)
    }

    @Test func theSampleLibraryStaysForTheNextTour() async throws {
        let model = AppModel(own: .inMemory(.full), container: nil)
        await model.start()
        await model.tour(true)
        let sample = try #require(model.session)
        await model.tour(false)
        #expect(model.session !== sample)
        await model.tour(true)
        #expect(model.session === sample)
    }

    // MARK: The tour and iOS

    /// By the time iOS has its answer, the user's own library can come up.
    @Test func theTourIsOverBeforeIOSAsks() async throws {
        var wasTouring: Bool?
        var model: AppModel?
        model = try await OwnPhotos().app { wasTouring = model?.isTouring }
        await model?.start()
        await model?.tour(true)
        await model?.askForAccess(sharesLibrary: false)
        #expect(wasTouring == false)
        #expect(model?.session?.isSample == false)
    }

    // MARK: Where the user is

    /// What was open in one library may not be in the other.
    @Test func noScreenOfOneLibraryIsOpenInTheOther() async throws {
        let model = AppModel(own: .inMemory(.full), container: nil)
        await model.start()
        open(in: model.navigator)
        await model.tour(true)
        expectNothingIsOpen(in: model.navigator)
        open(in: model.navigator)
        await model.tour(false)
        expectNothingIsOpen(in: model.navigator)
    }

    @Test func aChangeOfAccessClosesEveryScreen() async throws {
        let model = AppModel(own: .inMemory(.full, afterAsking: .limited), container: nil)
        await model.start()
        open(in: model.navigator)
        await model.askForAccess(sharesLibrary: false)
        try await until { model.access == .limited }
        await model.accessChanged()
        expectNothingIsOpen(in: model.navigator)
    }

    /// The line about the last tap would otherwise be there again when its library comes back.
    @Test func aLineAboutATapGoesAwayWhileTheOtherLibraryIsOnScreen() async throws {
        let model = AppModel(own: .inMemory(.full), container: nil)
        await model.start()
        let library = try #require(model.library)
        library.say("This is locked.")
        #expect(library.message != nil)
        // On a busy machine this can take longer than the line stays.
        await model.tour(true)
        try await until { library.message == nil }
    }

    /// A screen in several places, as one leaves them.
    private func open(in navigator: Navigator) {
        let photos: [ItemID] = ["beach-1", "beach-2"]
        let group = PhotoGroup(kind: .burst("beach"), members: photos, ranking: photos, lostOn: [:])
        navigator.go(to: .videos, [.item("waves", .videos)])
        navigator.go(to: .similar, [.group(group.id)])
        navigator.photosShown[.group(group.id)] = ["beach-2"]
        navigator.groupNow[group.id] = group
        navigator.go(to: .months, [.item("bench", .months)])
        navigator.go(to: .queue, [.item("cabin", .months)])
    }

    private func expectNothingIsOpen(
        in navigator: Navigator, _ location: SourceLocation = #_sourceLocation
    ) {
        #expect(navigator.place == .home, sourceLocation: location)
        #expect(navigator.groupNow.isEmpty, sourceLocation: location)
        for place in Place.tabs {
            #expect(navigator[pathOf: place].isEmpty, "\(place) in the narrow layout", sourceLocation: location)
        }
        for place in Place.allCases {
            navigator.go(to: .home)
            navigator.chosen = place
            #expect(navigator.path.isEmpty, "\(place) in the wide layout", sourceLocation: location)
            #expect(navigator.photosShown.isEmpty, "\(place)", sourceLocation: location)
        }
    }
}
