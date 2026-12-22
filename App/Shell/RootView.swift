import LookTwiceCore
import SwiftUI

/// The layout: tabs in a narrow window, a sidebar in a wide one.
struct RootView: View {
    @Environment(\.horizontalSizeClass) private var width
    @Environment(Navigator.self) private var navigator

    var body: some View {
        if Self.hasTabs(width) { TabLayout() } else { SidebarLayout(isFull: navigator.needsFullWidth) }
    }

    /// A phone has tabs whichever way it is held. A large one on its side counts as wide, and would change from one
    /// layout to the other each time it is turned.
    static func hasTabs(
        _ width: UserInterfaceSizeClass?, on device: UIUserInterfaceIdiom = UIDevice.current.userInterfaceIdiom
    ) -> Bool {
        width == .compact || device == .phone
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
                        PlaceScreen(place: place).modifier(OnTop(step: nil, tab: place))
                            .navigationDestination(for: Step.self) { step in
                                StepScreen(step: step).modifier(OnTop(step: step, tab: place))
                            }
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
    @State private var columns: NavigationSplitViewVisibility

    /// - Parameter isFull: the screen that is open needs all of the window, which has just become wide.
    init(isFull: Bool) { _columns = State(initialValue: isFull ? .detailOnly : .automatic) }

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
            // Each place is a screen of its own, so nothing of one is left in the next.
            PlaceStack(place: navigator.place).id(navigator.place)
        }
        .onChange(of: navigator.needsFullWidth) { columns = navigator.needsFullWidth ? .detailOnly : .automatic }
    }
}

/// The screens of one place in the wide layout.
private struct PlaceStack: View {
    let place: Place
    @Environment(Navigator.self) private var navigator
    @State private var isUp = false

    var body: some View {
        if isUp {
            // The split view empties the path of a stack that goes away, and by then the path is that of another place.
            let path = Binding { navigator.path } set: { if navigator.place == place { navigator.path = $0 } }
            NavigationStack(path: path) {
                PlaceScreen(place: place).modifier(OnTop(step: nil))
                    .navigationDestination(for: Step.self) { StepScreen(step: $0).modifier(OnTop(step: $0)) }
            }
        } else {
            // The stack of the last place goes first. If both change at once, the screen that comes up is told that it
            // has gone too, and what it has begun is cancelled.
            Color.clear.onAppear { isUp = true }
        }
    }
}

/// What every screen gets from the layout: messages at its foot, and its keys while it is the one in front.
private struct OnTop: ViewModifier {
    /// nil for the first screen of a place.
    let step: Step?
    var tab: Place?
    @Environment(Navigator.self) private var navigator
    @Environment(Session.self) private var session

    func body(content: Content) -> some View {
        content
            // A question about one item is answered before a key can reach the next.
            .environment(\.takesKeys, navigator.isInFront(step, onTab: tab) && session.override == nil)
            .messages()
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
