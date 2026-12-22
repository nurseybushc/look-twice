import LookTwiceCore
import SwiftUI
import Testing

@testable import LookTwice

/// Tabs or a sidebar, and the menu that has the same places.
@Suite(.timeLimit(.minutes(5))) struct LayoutTests {
    // MARK: The layout

    /// A large iPhone is as wide as a small iPad when it lies on its side.
    @Test(arguments: [UserInterfaceSizeClass.compact, .regular])
    func aPhoneHasTabsWhicheverWayItIsHeld(width: UserInterfaceSizeClass) {
        #expect(RootView.hasTabs(width, on: .phone))
    }

    @Test(arguments: [UIUserInterfaceIdiom.pad, .mac])
    func aWindowElsewhereHasASidebarOnceItIsWide(device: UIUserInterfaceIdiom) {
        #expect(RootView.hasTabs(.compact, on: device))
        #expect(!RootView.hasTabs(.regular, on: device))
    }

    // MARK: The menu

    private let places = Place.allCases.filter { $0 != .settings }

    private func app(_ gates: Gates = .allClosed) async throws -> AppModel {
        var photos = try await OwnPhotos()
        photos.gates = gates
        let model = photos.app()
        await model.start()
        await model.library?.engine.setSharesLibrary(false)
        return model
    }

    @Test func theMenuHasThePlacesOfThisBuildAndNoOthers() async throws {
        let closed = try await app()
        #expect(
            closed.commands(for: places).map(\.place) == [
                .home, .similar, .months, .videos, .screenRecordings, .screenshots, .livePhotos, .queue,
            ])
        var gates = Gates()
        (gates.utilityList, gates.copyJobs) = (true, true)
        #expect(try await app(gates).commands(for: places).map(\.place) == places)
    }

    /// There are ten digits, and in a build with every gate open as many places.
    @Test func everyPlaceHasAKeyOfItsOwn() async throws {
        var gates = Gates()
        (gates.utilityList, gates.copyJobs) = (true, true)
        let model = try await app(gates)
        let commands = model.commands(for: places) + model.commands(for: [.settings])
        #expect(commands.map(\.key.key.character) == Array("1234567890,"))
        #expect(commands.allSatisfy { $0.key.modifiers == .command })
    }

    @Test func aCommandDoesNothingBehindAQuestionASheetOrTheFinalReview() async throws {
        let model = AppModel(own: .inMemory(.full), container: nil)
        model.skipWelcome()
        #expect(!model.takesCommands)
        await model.start()
        #expect(model.takesCommands)

        for cover in [\Navigator.isCovered, \.hasSheet, \.hasQuestion] {
            model.navigator[keyPath: cover] = true
            #expect(!model.takesCommands)
            model.navigator[keyPath: cover] = false
        }
        model.showsWelcome = true
        #expect(!model.takesCommands)
        model.skipWelcome()
        await model.library?.delete("harbor", from: .months)
        #expect(!model.takesCommands)
        model.library?.override = nil
        #expect(model.takesCommands)
    }

    /// Whether to delete the sample photos is a question too.
    @Test func aCommandDoesNothingWhileTheTourAsksInThePlaceOfIOS() async throws {
        let model = AppModel(own: .inMemory(.declined), container: nil)
        model.skipWelcome()
        await model.start()
        let prompt = try #require(model.session?.samplePrompt)
        #expect(model.takesCommands)
        let asking = Task { await prompt.ask(1) }
        try await until { prompt.count == 1 }
        #expect(!model.takesCommands)
        prompt.answer(.dontAllow)
        _ = await asking.value
        #expect(model.takesCommands)
    }
}
