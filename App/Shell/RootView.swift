import LookTwiceCore
import SwiftUI

/// The layout: tabs in a narrow window, a sidebar in a wide one.
struct RootView: View {
    @Environment(\.horizontalSizeClass) private var width
    @Environment(Navigator.self) private var navigator

    var body: some View {
        @Bindable var navigator = navigator
        // A stack stays when the layouts swap. Without it SwiftUI takes a question that is up for that of the old layout,
        // and tells the app that it is over.
        ZStack {
            if Self.hasTabs(width) { TabLayout() } else { SidebarLayout(isFull: navigator.needsFullWidth) }
        }
        .sheet(item: $navigator.asking) { MakeCopySheet(items: $0.items) }
        .fullScreenCover(isPresented: $navigator.asksForAccess) { WelcomeScreen(startsWithAccess: true) }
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
                    PlaceStack(place: place, tab: place, path: $navigator[pathOf: place])
                } label: {
                    Label(place.shortName, systemImage: place.symbol)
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
            // After each choice in its sidebar the split view closes what is open beside it. By then that is the place
            // that comes up, and with a screen open in both places the new one stayed empty. It spares a list that is
            // being edited, which looks and works the same.
            .environment(\.editMode, .constant(.active))
        } detail: {
            // Each place is a screen of its own, so nothing of one is left in the next.
            PlaceStack(place: navigator.place, path: $navigator.path).id(navigator.place)
                .transaction(value: navigator.place) { $0.disablesAnimations = true }
        }
        .onChange(of: navigator.needsFullWidth) { columns = navigator.needsFullWidth ? .detailOnly : .automatic }
    }
}

/// The first screen of a place, and what the user has opened on top of it.
private struct PlaceStack: View {
    let place: Place
    /// The tab it is in, in the narrow layout.
    var tab: Place?
    @Binding var path: [Step]

    var body: some View {
        NavigationStack(path: $path) {
            PlaceScreen(place: place).modifier(OnTop(step: nil, tab: tab))
                .navigationDestination(for: Step.self) { step in
                    // A stack tells its screens apart by how deep they are. Without a name of its own, a screen hands
                    // its state on to the one that takes its spot, and a photo would show the original of another.
                    StepScreen(step: step).modifier(OnTop(step: step, tab: tab)).id(step)
                }
        }
    }
}

/// What every screen gets from the layout: messages at its foot, its keys while it is the one in front, and a moment to
/// be seen before it takes a tap.
private struct OnTop: ViewModifier {
    /// nil for the first screen of a place.
    let step: Step?
    var tab: Place?
    @Environment(Navigator.self) private var navigator
    @Environment(Session.self) private var session

    func body(content: Content) -> some View {
        content
            .environment(\.takesKeys, navigator.isInFront(step, onTab: tab) && !session.isAsking)
            .messages()
            .settles()
    }
}

private struct PlaceRow: View {
    let place: Place
    var count = 0

    var body: some View {
        Label(place.name, systemImage: place.symbol)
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
