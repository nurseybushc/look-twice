import LookTwiceCore
import SwiftUI

/// What Photos access is for, and the one question the app can't answer by itself.
struct AccessStep: View {
    let close: () -> Void

    @Environment(AppModel.self) private var model
    @State private var sharesLibrary: Bool?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 12) {
                    // iOS asks only once. The app can have been closed between that answer and the end of the welcome.
                    let asks = model.access == .notAsked
                    if asks {
                        Text("iOS asks next whether this app may use your photos. With them, the app can:")
                    } else {
                        Text("With your photos, the app can:")
                    }
                    ForEach(Purpose.all(model.ownGates), id: \.symbol) { $0 }
                    if asks { Text("You can choose only some photos. Then the app sees those and no others.") }
                }
                SharedLibraryQuestion(answer: $sharesLibrary)
            }
            .padding(24)
            .readableColumn()
        }
        .navigationTitle("Your photos")
        .navigationBarTitleDisplayMode(.inline)
        .actionBar {
            Button("Continue") {
                guard let sharesLibrary else { return }
                // Closed first, because the library that opens brings screens of its own.
                close()
                Task { await model.askForAccess(sharesLibrary: sharesLibrary) }
            }
            .buttonStyle(.roomy(prominent: true, wide: true))
            .disabled(sharesLibrary == nil)
            .key(.defaultAction)
        }
    }
}

struct Purpose: View {
    let line: LocalizedStringResource
    let symbol: String
    @ScaledMetric private var column = 28.0

    /// What this version uses the user's photos for.
    static func all(_ gates: Gates) -> [Purpose] {
        var all = [Purpose(line: "show you similar photos and large videos", symbol: "square.on.square")]
        if gates.copyJobs {
            all.append(
                Purpose(line: "save the smaller copies you ask for", symbol: "arrow.down.right.and.arrow.up.left"))
        }
        if gates.realDeletes { all.append(Purpose(line: "delete what you confirm", symbol: "trash")) }
        return all
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(.tint).frame(width: column).accessibilityHidden(true)
            Text(line)
        }
    }
}
