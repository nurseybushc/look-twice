import LookTwiceCore
import SwiftUI

/// Look-alike photos and bursts, one card per group, newest first.
struct SimilarScreen: View {
    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var textSize
    /// Where the cards stay while others come in, or a tap would land on another group.
    @State private var order = HeldOrder<PhotoGroup.ID>()
    @State private var width = 0.0

    var body: some View {
        let groups = navigator.showsReviewed ? session.overview.groupsReviewed : session.overview.groupsToReview
        List {
            Section {
                Shelves()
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
            Section {
                ForEach(order.ids.isEmpty ? groups : order.ids, id: \.self) { id in
                    // One container, whatever is in it. A list that can't count its rows ahead builds them all at once.
                    VStack { GroupCard(id: id, isWide: width > 500 && !textSize.isAccessibilitySize) }
                }
            }
            Section { EndOfList(isEmpty: groups.isEmpty) }
                .listRowBackground(Color.clear)
        }
        .listSectionSpacing(16)
        // Each card has a row of its own, and looks as if it had a section of its own.
        .listRowSpacing(16)
        .readableRows()
        // Keep all takes its card away, and the next one comes up in its place.
        .settles(after: order.moves)
        .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        .title(of: .similar)
        .onChange(of: groups, initial: true) { take(groups) }
        // In a tab this screen stays alive while the user is in another one.
        .onChange(of: navigator.visits) {
            order = HeldOrder()
            take(groups)
        }
    }

    private func take(_ groups: [PhotoGroup.ID]) {
        // All at once. While the queue is ahead of the list, each one would have to be searched for.
        let photos = Dictionary(uniqueKeysWithValues: session.queue.groups.map { ($0.id, $0.members) })
        order.take(groups) { photos[$0] ?? [] }
    }
}

/// To review, or Reviewed, each with its count.
private struct Shelves: View {
    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        @Bindable var navigator = navigator
        let picker = Picker("Groups", selection: $navigator.showsReviewed) {
            Text("To review (\(session.overview.groupsToReview.count))").frame(minHeight: 44).tag(false)
            Text("Reviewed (\(session.overview.groupsReviewed.count))").frame(minHeight: 44).tag(true)
        }
        .labelsHidden()
        // One view, or each option would count as a view of its own.
        let rows = VStack(spacing: 0) { picker.pickerStyle(.inline) }
        // A segmented control does not grow with the text, and its regular size is lower than 44 points.
        Group {
            if textSize.isAccessibilitySize {
                rows
            } else {
                ViewThatFits(in: .horizontal) {
                    picker.pickerStyle(.segmented).controlSize(.large)
                    rows
                }
            }
        }
        .background {
            // A picker takes no key.
            Button("Show the other groups") { navigator.showsReviewed.toggle() }.key(.otherShelf).hidden()
        }
    }
}

/// Whether there is more to come. Not done yet is not the same as nothing found.
private struct EndOfList: View {
    /// There is no card above.
    let isEmpty: Bool
    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator

    var body: some View {
        // The cards come a moment after the groups. Until then nothing is said about them.
        let isEmpty = isEmpty && !session.queue.groups.contains { $0.isReviewed == navigator.showsReviewed }
        VStack(alignment: .leading, spacing: 8) {
            if navigator.showsReviewed {
                if isEmpty { Text("No group is under Reviewed. Keep all moves one here.") }
            } else if session.mayFindGroups {
                StillLooking(isEmpty: isEmpty)
            } else {
                if isEmpty {
                    if session.queue.groups.isEmpty {
                        Text("No groups were found.")
                        if session.status.access == .limited { Text("This app sees only the photos you choose.") }
                    } else {
                        Text("Every group is reviewed.")
                    }
                }
                Text("For exact duplicates, look in Photos, under Utilities, Duplicates.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// The library is being read, or its photos are being compared, or that waits.
private struct StillLooking: View {
    let isEmpty: Bool
    @Environment(Session.self) private var session
    @State private var isPaused = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .leading) {
                if !isPaused {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Still looking.")
                    }
                }
                // Only comparing is ever paused. The line takes no room while it is not.
                VStack { if !session.isGathering { PauseLine() } }
                    .onGeometryChange(for: Bool.self) { $0.size.height > 0 } action: { isPaused = $0 }
            }
            if isEmpty {
                Text("Groups appear here as they are found.")
            } else {
                Text("More groups may appear.")
            }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}
