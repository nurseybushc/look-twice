import LookTwiceCore
import SwiftUI

/// Whether a delete can take photos away from other people. No API tells, so the app asks.
struct SharedLibraryQuestion: View {
    @Binding var answer: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Do you use an iCloud Shared Photo Library?").font(.headline).accessibilityAddTraits(.isHeader)
            Text("Choose Yes if you are not sure. It only adds one thing to confirm before you delete.").font(.subheadline)
            Choice(title: "Yes", isChosen: answer == true) { answer = true }.key(.yes)
            Choice(title: "No", isChosen: answer == false) { answer = false }.key(.no)
        }
        // In Settings both are in one row, and a tap beside them would press both.
        .buttonStyle(.plain)
    }
}

/// The question by itself, when the answer was erased with the rest of what the app had stored.
struct SharedLibrarySheet: View {
    /// Of the user's own library.
    let engine: ReviewEngine

    @Environment(\.dynamicTypeSize) private var textSize
    @State private var answer: Bool?

    var body: some View {
        ScrollView { SharedLibraryQuestion(answer: $answer).padding(24).readableColumn() }
            .actionBar(isSolid: false) {
                Button("Continue") { Task { await engine.setSharesLibrary(answer) } }
                    .buttonStyle(.roomy(prominent: true, wide: true))
                    .disabled(answer == nil)
                    .key(.defaultAction)
            }
            .takesKeysFromBelow(noting: \.hasQuestion)
            .presentationDetents(textSize.isAccessibilitySize ? [.large] : [.medium, .large])
            // Without an answer the final review could leave out the statement that needs a tick.
            .interactiveDismissDisabled()
    }
}
