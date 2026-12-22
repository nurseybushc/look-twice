import LookTwiceCore
import SwiftUI

/// What the app does, then what Photos access is for. iOS asks for access only at the end of the second step.
struct WelcomeScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var height
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var showsAccess: Bool

    /// - Parameter startsWithAccess: the user has seen the first step and wants to review their own photos.
    init(startsWithAccess: Bool = false) { _showsAccess = State(initialValue: startsWithAccess) }

    var body: some View {
        NavigationStack {
            Group {
                if textSize.isAccessibilitySize {
                    // Two buttons this large would leave little room for the text they are about.
                    ScrollView {
                        VStack(alignment: .leading, spacing: 28) {
                            text
                            buttons
                        }
                        .padding(24)
                        .readableColumn()
                    }
                } else {
                    ScrollView { text.padding(24).readableColumn() }.actionBar { buttons }
                }
            }
            // Only the step in front takes a key. Both have the same one.
            .environment(\.takesKeys, !showsAccess)
            .navigationDestination(isPresented: $showsAccess) {
                AccessStep { dismiss() }.environment(\.takesKeys, true)
            }
        }
        .takesKeysFromBelow()
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Look Twice").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Text("Find photos that look alike and videos that take a lot of space, and delete only what you have looked at.")
                    .font(.title3)
            }
            Point(
                title: "Nothing is picked for you",
                line: "The app sorts and suggests. What goes into the delete queue is up to you.",
                symbol: "hand.tap")
            Point(
                title: "You confirm every delete",
                line: "You see the whole list first. Then iOS asks once more.",
                symbol: "checkmark.shield")
            Point(
                title: "Everything stays on this device",
                line: "The app has no account and never goes online.",
                symbol: "iphone")
        }
    }

    private var buttons: some View {
        // Next to each other on a phone on its side, which has little height.
        let layout = height == .compact ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 8))
        return layout {
            Button("Continue") { showsAccess = true }
                .buttonStyle(.roomy(prominent: true, wide: true))
                .key(.defaultAction)
            Button("Try with sample photos") {
                dismiss()
                // On a Mac access can outlast the app, and then their own photos would come up.
                if model.access.reach > 0 { Task { await model.tour(true) } }
            }
            .buttonStyle(.roomy(wide: true))
        }
    }
}

private struct Point: View {
    let title: LocalizedStringResource
    let line: LocalizedStringResource
    let symbol: String
    @ScaledMetric private var column = 40.0
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Reflow(spacing: 14) {
            Image(systemName: symbol)
                .font(.title)
                .foregroundStyle(.tint)
                .frame(minWidth: textSize.isAccessibilitySize ? nil : column)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(line).font(.subheadline)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Text that is read stays within a readable width.
    func readableColumn() -> some View {
        frame(maxWidth: 560, alignment: .leading).frame(maxWidth: .infinity)
    }
}
