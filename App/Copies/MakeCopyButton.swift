import LookTwiceCore
import SwiftUI

/// Starts a smaller copy of a video or a Live Photo, or leads to the one there is. It is not there while
/// the feature is switched off.
struct MakeCopyButton: View {
    let row: AssetRow
    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator
    @State private var isAsking = false

    var body: some View {
        if session.engine.gates.copyJobs, row.moves {
            // The sheet belongs to whichever button there is. A copy can get ready while the user reads there, and with
            // the button that opened it the sheet would go.
            VStack {
                if session.copyRunner.holds(row.id) {
                    Button("See its copy being made", systemImage: symbol) { navigator.go(to: .copies) }
                } else if let copy {
                    Button("Compare with its smaller copy", systemImage: "rectangle.on.rectangle") {
                        navigator.open(.copyCompare(copy))
                    }
                    .key(.compare)
                } else {
                    Button("Make a smaller copy", systemImage: symbol) { isAsking = true }.key(.makeCopy)
                }
            }
            // Handed over by name: in the wide layout a sheet gets nothing from the screen it belongs to.
            .sheet(isPresented: $isAsking) {
                MakeCopySheet(items: [row.id]).environment(session).environment(navigator)
            }
        }
    }

    private let symbol = "arrow.down.right.and.arrow.up.left"

    private var copy: ItemID? { session.overview.copies.first { $0.hasPassed && $0.originals == [row.id] }?.copy }
}
