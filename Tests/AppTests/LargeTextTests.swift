import SwiftUI
import Testing

@testable import LookTwice

/// The parts of the app in the largest text.
@Suite(.timeLimit(.minutes(5))) struct LargeTextTests {
    /// Once some of its words wrap, a list offers a row less height than it needs. This row is like those of the queue.
    @Test func nothingIsSqueezedInARowOfAList() async throws {
        let album = try await Album(["a", "b"])
        let photo = try #require(album.session.index.rows["a"])
        func row(_ measured: @escaping (String, Double) -> Void) -> some View {
            func measure(_ name: String, _ part: some View) -> some View {
                part.onGeometryChange(for: Double.self) { $0.size.height } action: { measured(name, $0) }
            }
            return VStack(alignment: .leading) {
                Reflow {
                    measure("tick", Tick(isOn: .constant(true), shape: "circle") {})
                    ItemLink(row: photo, source: .groups) {}
                    measure("button", Button("Keep") {}.buttonStyle(.roomy))
                }
                Text(photo.spokenName)
            }
        }
        var inList: [String: Double] = [:]
        var outside: [String: Double] = [:]
        let screen = try await OnScreen(
            VStack {
                NavigationStack { List { row { inList[$0] = $1 } } }
                ScrollView { row { outside[$0] = $1 } }
            }
            // As narrow as a phone.
            .frame(width: 390)
            .dynamicTypeSize(.accessibility5), in: album.model)
        defer { screen.close() }
        try await screen.until { inList.count == 2 && outside.count == 2 }
        try await screen.untilDrawn()
        #expect(inList == outside)
        // With words of the usual size both are 44 points high, whatever a list does.
        #expect(outside.values.allSatisfy { $0 > 60 })
    }

    /// There the page of a month is longer than the screen, and Delete and Keep are in reach at every place of it.
    @Test func theNextPhotoOfAMonthComesUpWithItsPicture() async throws {
        // A month begins with its oldest photo.
        let album = try await Album(["later"], ["earlier"])
        album.pictures.paints = ["earlier": .magenta, "later": .green]
        let month = try #require(album.session.overview.months.months.first)
        album.navigator.go(to: .months, [.month(month.month, start: month.start)])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        screen.window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        try await screen.until("The first photo") { screen.paints() == [.magenta] }
        try await screen.untilDrawn()

        let page = try #require(screen.lists.first)
        try await screen.until("The end of the page") {
            // SwiftUI goes back to the top when the page gets longer, unless a finger has moved it.
            page.contentOffset.y = page.contentSize.height
            return screen.paints().isEmpty
        }
        try await screen.press("k")
        try await screen.until("The next photo") { screen.paints() == [.green] }
    }

    /// Delete and Keep one above the other would leave it a strip.
    @Test func aPhotoOfAMonthStaysLargeOnAPhoneOnItsSide() async throws {
        let album = try await Album(["a"])
        album.pictures.paints = ["a": .magenta]
        let month = try #require(album.session.overview.months.months.first)
        album.navigator.go(to: .months, [.month(month.month, start: month.start)])
        let screen = try await OnScreen(in: album.model)
        defer { screen.close() }
        try await screen.resize(to: OnScreen.phoneOnItsSide)
        func spots() async throws -> Int {
            try await screen.until("The photo") { screen.paints() == [.magenta] }
            try await screen.untilDrawn()
            return screen.spots().count
        }
        let usual = try await spots()
        screen.window.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        // At least half as high as with words of the usual size.
        #expect(try await spots() > usual / 4)
    }
}
