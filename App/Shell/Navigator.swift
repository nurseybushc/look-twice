import LookTwiceCore
import SwiftUI

/// An entry of the sidebar. The narrow layout has a tab for four of them and reaches the rest from Home.
enum Place: String, Hashable, CaseIterable {
    case home, similar, months
    case videos, screenRecordings, screenshots, livePhotos, utility
    case copies, queue, settings

    static let tabs: [Place] = [.home, .similar, .months, .queue]
    static let lists = TriageList.Kind.allCases.map(\.place)
}

extension Gates {
    /// Whether this build has a place.
    func offers(_ place: Place) -> Bool {
        switch place {
        case .utility: utilityList
        case .copies: copyJobs
        default: true
        }
    }
}

/// A screen that opens on top of another. `NavigationLink(value:)` takes one in either layout.
enum Step: Hashable {
    /// Opens on top of Home in the narrow layout, and in the sidebar’s place in the wide one.
    case place(Place)
    /// Opens at one of its photos, or at its keeper.
    case group(PhotoGroup.ID, at: ItemID? = nil)
    /// Two photos of one group, side by side.
    case compare(PhotoGroup.ID, ItemID, ItemID)
    /// One item by itself, with the list it was opened from.
    case item(ItemID, DecisionSource)
    /// `start` tells two months apart that share a year number, as they do in calendars with eras.
    case month(YearMonth, start: Date? = nil)
    /// A copy that passed both checks, beside its original.
    case copyCompare(ItemID)
    /// How much of the library was compared, and what was left out.
    case coverage
}

/// Where the user is. Both layouts read it, so resizing a window keeps the user's place.
@Observable
final class Navigator {
    private(set) var place = Place.home { didSet { if place != oldValue { visits += 1 } } }
    /// Goes up whenever the user goes to another place. A list that holds its rows in place sorts them anew after that.
    private(set) var visits = 0
    /// How deep the user is in each place.
    private var steps: [Place: [Step]] = [:] {
        didSet {
            // A group or comparison that was opened or closed, in whichever way, starts where its step says.
            for place in Set(steps.keys).union(oldValue.keys) {
                let before = Set(oldValue[place] ?? [])
                for step in before.symmetricDifference(steps[place] ?? []) {
                    shown[place]?[step] = nil
                    // One that was closed is on screen until it has slid away, and shows its group until then.
                    guard !before.contains(step) else { continue }
                    switch step {
                    case .group(let id, _), .compare(let id, _, _): groupNow[id] = nil
                    default: break
                    }
                }
            }
        }
    }
    /// The place on top of Home in the narrow layout. It stays there while another tab is on screen.
    private var onHome: Place?
    /// The photos on screen in each open group and comparison. The two layouts have no view in common, so a view alone
    /// would forget them when a window is resized.
    private var shown: [Place: [Step: [ItemID]]] = [:]
    /// Those of the present place. Another one can have the same group open at another photo.
    var photosShown: [Step: [ItemID]] {
        get { shown[place] ?? [:] }
        set { shown[place] = newValue }
    }
    /// An open group as it is now, under the name it was opened with. Grouped again, it has another one.
    var groupNow: [PhotoGroup.ID: PhotoGroup] = [:]
    /// Whether Similar shows the groups that were kept whole.
    var showsReviewed = false
    /// The final review covers everything else, and what comes up then belongs to it.
    var isCovered = false
    /// A sheet that a screen has opened, or the welcome screen.
    var hasSheet = false
    /// The question about the Shared Library is open. It is a sheet too, but nobody opens it: it waits until nothing
    /// else is on top, and must not wait for itself.
    var hasQuestion = false
    /// What the sheet about smaller copies is open for. The screen that asked is drawn anew when a phone is turned or a
    /// window gets wider, and a sheet of its own would go with it.
    var asking: CopyQuestion?
    /// Nothing is on top of the screens.
    var isClear: Bool { !isCovered && !hasSheet && !hasQuestion }

    /// Whether a screen is on top of everything else.
    /// - Parameters:
    ///   - step: nil for the first screen of a place.
    ///   - tab: the tab it is in, in the narrow layout.
    func isInFront(_ step: Step?, onTab tab: Place? = nil) -> Bool {
        let path = tab.map { self[pathOf: $0] } ?? path
        return isClear && (tab ?? self.tab) == self.tab && path.last == step
    }

    /// - Parameter steps: nil for the place as the user left it.
    func go(to place: Place, _ steps: [Step]? = []) {
        self.place = place
        if let steps {
            self.steps[place] = steps
            if place == .similar, steps.isEmpty { showsReviewed = false }
        }
        if !Place.tabs.contains(place) { onHome = place }
        if place == .home { onHome = nil }
    }

    /// Another library is on screen, or another part of the same one. What was open may not be in it.
    func startOver() {
        steps = [:]
        shown = [:]
        groupNow = [:]
        showsReviewed = false
        asking = nil
        go(to: .home)
    }

    func open(_ step: Step) { path.append(step) }

    /// Leaves the screen on top. A place that has no tab was opened from Home.
    func back() {
        if steps[place]?.popLast() == nil, !Place.tabs.contains(place) { go(to: .home) }
    }

    // MARK: The wide layout

    /// Two pictures side by side get the whole width.
    var needsFullWidth: Bool {
        switch path.last {
        case .compare, .copyCompare: true
        default: false
        }
    }

    /// The place chosen in the sidebar. Choosing the present one again goes back to its start.
    var chosen: Place? {
        get { place }
        set { if let newValue { go(to: newValue, newValue == place ? [] : nil) } }
    }

    var path: [Step] {
        get { steps[place] ?? [] }
        set {
            if case .place(let place) = newValue.last { go(to: place) } else { steps[place] = newValue.openedOnce }
        }
    }

    // MARK: The narrow layout

    var tab: Place {
        get { Place.tabs.contains(place) ? place : .home }
        set { place = newValue == .home ? onHome ?? .home : newValue }
    }

    /// The stack of one tab. Home's can start with another place.
    subscript(pathOf tab: Place) -> [Step] {
        get {
            guard tab == .home, let onHome else { return steps[tab] ?? [] }
            return [.place(onHome)] + (steps[onHome] ?? [])
        }
        set {
            let path = newValue.openedOnce
            guard tab == .home else { return steps[tab] = path }
            let wasOnScreen = self.tab == .home
            if case .place(let place) = path.first {
                onHome = place
                steps[place] = Array(path.dropFirst())
            } else {
                onHome = nil
                steps[.home] = path
            }
            if wasOnScreen { place = onHome ?? .home }
        }
    }
}

extension Array where Element: Equatable {
    /// The path of a stack without the second half of a double tap. SwiftUI adds a step for each tap on a link, and the
    /// same screen would open on top of itself.
    var openedOnce: [Element] { count > 1 && self[count - 1] == self[count - 2] ? dropLast() : self }
}

extension Place {
    var name: LocalizedStringResource {
        switch self {
        case .home: "Home"
        case .similar: "Similar photos"
        case .months: "Months"
        case .videos: "Videos"
        case .screenRecordings: "Screen recordings"
        case .screenshots: "Screenshots"
        case .livePhotos: "Live Photos"
        case .utility: "Utility images"
        case .copies: "Smaller copies"
        case .queue: "Delete queue"
        case .settings: "Settings"
        }
    }

    /// The name on a tab, where there is less room.
    var shortName: LocalizedStringResource {
        switch self {
        case .similar: "Similar"
        case .queue: "Queue"
        default: name
        }
    }

    var symbol: String {
        switch self {
        case .home: "house"
        case .similar: "square.on.square"
        case .months: "calendar"
        case .videos: "video"
        case .screenRecordings: "record.circle"
        case .screenshots: "camera.viewfinder"
        case .livePhotos: "livephoto"
        case .utility: "doc.text.image"
        case .copies: "arrow.down.right.and.arrow.up.left"
        case .queue: "tray.full"
        case .settings: "gearshape"
        }
    }
}
