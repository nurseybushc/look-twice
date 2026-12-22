import LookTwiceCore
import SwiftUI

/// Look-alike photos and bursts, one card per group, newest first.
struct SimilarScreen: View {
    @Environment(Session.self) private var session
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var showsReviewed = false
    @State private var width = 0.0

    /// What a person reads stays this narrow in a wide window.
    private static let readable = 700.0

    var body: some View {
        let groups = showsReviewed ? session.overview.groupsReviewed : session.overview.groupsToReview
        List {
            Section {
                Shelves(showsReviewed: $showsReviewed)
            } footer: {
                if session.engine.gates.offeredLevels.isEmpty {
                    Text("Look-alike photos are not grouped in this version. Bursts are listed.")
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .padding(.top, 8)
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            ForEach(groups, id: \.self) { id in
                Section { GroupCard(id: id, isWide: width > 500 && !textSize.isAccessibilitySize) }
            }
            Section { EndOfList(isEmpty: groups.isEmpty, showsReviewed: showsReviewed) }
                .listRowBackground(Color.clear)
        }
        .listSectionSpacing(16)
        .safeAreaPadding(.horizontal, max(0, (width - Self.readable) / 2 - 20))
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .navigationTitle("Similar photos")
        // The largest text would cut the large title short.
        .navigationBarTitleDisplayMode(textSize.isAccessibilitySize ? .inline : .automatic)
    }
}

/// To review, or Reviewed, each with its count.
private struct Shelves: View {
    @Binding var showsReviewed: Bool
    @Environment(Session.self) private var session
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let picker = Picker("Groups", selection: $showsReviewed) {
            Text("To review (\(session.overview.groupsToReview.count))").tag(false)
            Text("Reviewed (\(session.overview.groupsReviewed.count))").tag(true)
        }
        .labelsHidden()
        // A segmented control does not grow with the text.
        if textSize.isAccessibilitySize { picker.pickerStyle(.inline) } else { picker.pickerStyle(.segmented) }
    }
}

/// Whether there is more to come. Still comparing is not the same as nothing found.
private struct EndOfList: View {
    let isEmpty: Bool
    let showsReviewed: Bool
    @Environment(Session.self) private var session

    var body: some View {
        if session.status.isAnalyzing, !showsReviewed {
            HStack(spacing: 12) {
                ProgressView()
                if isEmpty {
                    Text("Still comparing your photos. Groups appear here as they are found.")
                } else {
                    Text("Still comparing. More groups may appear.")
                }
            }
            .font(.subheadline)
            .accessibilityElement(children: .combine)
        } else if isEmpty {
            if showsReviewed {
                Text("No group is under Reviewed. Keep all moves one here.")
            } else if !session.overview.groupsReviewed.isEmpty {
                Text("Every group is reviewed.")
            } else {
                Text("No groups were found.")
            }
        }
    }
}
