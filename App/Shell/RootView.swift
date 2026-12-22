import LookTwiceCore
import SwiftUI

/// The layout: tabs in a narrow window, a sidebar in a wide one.
struct RootView: View {
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        if width == .compact { TabLayout() } else { SidebarLayout() }
    }
}

private struct TabLayout: View {
    @Environment(Navigator.self) private var navigator
    @Environment(Session.self) private var session

    var body: some View {
        @Bindable var navigator = navigator
        TabView(selection: $navigator.tab) {
            ForEach(Place.tabs, id: \.self) { place in
                Tab(value: place) {
                    NavigationStack(path: $navigator[pathOf: place]) {
                        PlaceScreen(place: place).messages()
                            .navigationDestination(for: Step.self) { StepScreen(step: $0).messages() }
                    }
                } label: {
                    Label { Text(place.shortName) } icon: { Image(systemName: place.symbol) }
                }
                .badge(place == .queue ? session.queue.decisions.count : 0)
            }
        }
    }
}

private struct SidebarLayout: View {
    @Environment(Navigator.self) private var navigator
    @Environment(Session.self) private var session
    @State private var columns = NavigationSplitViewVisibility.automatic

    var body: some View {
        @Bindable var navigator = navigator
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: $navigator.chosen) {
                Section {
                    PlaceRow(place: .home)
                    PlaceRow(place: .similar)
                    PlaceRow(place: .months)
                }
                Section("Largest items") {
                    ForEach(session.places(among: Place.lists), id: \.self) { PlaceRow(place: $0) }
                }
                Section {
                    ForEach(session.places(among: [.copies]), id: \.self) { PlaceRow(place: $0) }
                    PlaceRow(place: .queue, count: session.queue.decisions.count)
                    PlaceRow(place: .settings)
                }
            }
            .navigationTitle("Look Twice")
        } detail: {
            NavigationStack(path: $navigator.path) {
                PlaceScreen(place: navigator.place).messages()
                    .navigationDestination(for: Step.self) { StepScreen(step: $0).messages() }
            }
            // Each place is a screen of its own, so nothing of one is left in the next.
            .id(navigator.place)
        }
        .onChange(of: navigator.needsFullWidth) { columns = navigator.needsFullWidth ? .detailOnly : .automatic }
    }
}

struct PlaceRow: View {
    let place: Place
    var count = 0

    var body: some View {
        Label { Text(place.name) } icon: { Image(systemName: place.symbol) }
            .accessibilityIdentifier(place.rawValue)
            // Before the tag. Around it, a badge hides from the list which place the row stands for.
            .badge(count)
            .tag(place)
    }
}

/// The first screen of a place.
private struct PlaceScreen: View {
    let place: Place

    var body: some View {
        switch place {
        case .home: HomeScreen()
        case .similar: SimilarScreen()
        case .months: MonthsScreen()
        case .videos, .screenRecordings, .screenshots, .livePhotos, .utility: ListScreen(place: place)
        case .copies: CopiesScreen()
        case .queue: QueueScreen()
        case .settings: SettingsScreen()
        }
    }
}

private struct StepScreen: View {
    let step: Step

    var body: some View {
        switch step {
        case .place(let place): PlaceScreen(place: place)
        case .group(let id, let item): GroupScreen(id: id, at: item)
        case .compare(let group, let left, let right): CompareScreen(group: group, left: left, right: right)
        case .item(let item, let source): ItemScreen(item: item, source: source)
        case .month(let month, let start): MonthScreen(month: month, start: start)
        case .copyCompare(let copy): CopyCompareScreen(copy: copy)
        case .coverage: CoverageScreen()
        }
    }
}
