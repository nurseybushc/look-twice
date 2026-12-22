import SwiftUI
import Testing

@testable import LookTwice

/// The parts of the app in the largest text.
@Suite(.enabled { await OnScreen.isPossible }, .timeLimit(.minutes(5))) struct LargeTextTests {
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
            .dynamicTypeSize(.accessibility5)
            .environment(album.navigator).environment(album.session))
        defer { screen.close() }
        try await screen.until { inList.count == 2 && outside.count == 2 }
        try await screen.untilDrawn()
        #expect(inList == outside)
    }
}
