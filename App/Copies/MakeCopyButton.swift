import LookTwiceCore
import SwiftUI

/// Starts a smaller copy of a video or a Live Photo. It is not there while the feature is switched off.
struct MakeCopyButton: View {
    let row: AssetRow
    @Environment(Session.self) private var session

    var body: some View {
        if session.engine.gates.copyJobs, row.moves {
            Button("Make a smaller copy", systemImage: "arrow.down.right.and.arrow.up.left") {}
        }
    }
}
