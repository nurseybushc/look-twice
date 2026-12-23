import LookTwiceCore
import SwiftUI

/// Starts a smaller copy of a video or a Live Photo, or leads to the one there is. It is not there while
/// the feature is switched off.
struct MakeCopyButton: View {
    let row: AssetRow
    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator

    var body: some View {
        // A copy of the original is better than one of its copy, and the app would take the original and the copy of a
        // copy for strangers.
        if session.engine.gates.copyJobs, row.moves, session.originals(of: row).isEmpty {
            if session.copyRunner.holds(row.id) {
                Button("See its copy being made", systemImage: Place.copies.symbol) { navigator.go(to: .copies) }
            } else if let copy {
                Button("Compare with its smaller copy", systemImage: "rectangle.on.rectangle") {
                    navigator.open(.copyCompare(copy))
                }
                .key(.compare)
            } else {
                Button("Make a smaller copy", systemImage: Place.copies.symbol) {
                    session.askAboutCopies(of: [row.id], over: navigator)
                }
                .key(.makeCopy)
            }
        }
    }

    private var copy: ItemID? { session.overview.copies.first { $0.hasPassed && $0.originals == [row.id] }?.copy }
}
