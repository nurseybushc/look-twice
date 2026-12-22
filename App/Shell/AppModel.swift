import LookTwiceCore
import SwiftUI

/// How the user's own library is reached: through Photos in the app, and in memory in a test.
struct OwnLibrary {
    /// Opens it at whatever access there is. It must not make iOS ask for any.
    var open: () async throws -> Session
    /// Makes iOS ask, and returns once the user has answered.
    var askForAccess: () async -> Void
    /// Opens the iOS sheet that adds photos to a limited selection.
    var chooseMore: () -> Void
}

/// Which library the screens show: the user's own while there is access to it, else the sample library.
@Observable
final class AppModel {
    enum Phase {
        case opening, ready
        /// The app's journals or store could not be read, so nothing may be reviewed or deleted.
        case unreadable
    }

    private(set) var phase = Phase.opening
    /// Open at every access level, because a cut in access has to be settled before anything else.
    private(set) var library: Session?
    private var sample: Session?
    private var openingSample: Task<Void, any Error>?
    /// The user looks at the sample library although their own is open to the app.
    private(set) var isTouring = false
    let navigator = Navigator()
    private let own: OwnLibrary
    /// nil in a build that has nowhere to share anything.
    private let container: CountsContainer?
    private var starting: Task<Void, Never>?
    /// The access the screens are set up for.
    private var accessShown = PhotosAccess.notAsked
    /// Where a link or a Shortcut wants to go, until the app is ready for it.
    private var asked: (place: Place, steps: [Step])?

    var showsWelcome = !UserDefaults.standard.bool(forKey: "hasSeenWelcome") {
        didSet { UserDefaults.standard.set(!showsWelcome, forKey: "hasSeenWelcome") }
    }

    init(own: OwnLibrary, container: CountsContainer? = CountsContainer(of: .main)) {
        self.own = own
        self.container = container
    }

    var session: Session? { showsOwnLibrary ? library : sample }
    var access: PhotosAccess { library?.status.access ?? .notAsked }
    /// What this build offers for the user's own library, also while the sample library is on screen.
    var ownGates: Gates { library?.engine.gates ?? .allClosed }
    private var showsOwnLibrary: Bool { access.reach > 0 && !isTouring }

    /// Opens the user's library first, whatever the access. That settles unfinished work and erases what
    /// can no longer be fetched. A call while this is under way waits for it.
    func start() async {
        if phase != .ready, starting == nil {
            starting = Task {
                await openLibraries()
                starting = nil
            }
        }
        await starting?.value
    }

    private func openLibraries() async {
        phase = .opening
        do {
            if library == nil {
                let opened = try await own.open()
                opened.counts = container.map { CountsWriter(opened.engine, in: $0) }
                await opened.start()
                library = opened
                accessShown = access
            }
            try await openSampleIfNeeded()
            phase = .ready
            goWhereAsked()
        } catch {
            phase = .unreadable
        }
    }

    func enterForeground() async {
        // The launch brings the app to the foreground too, while its library is being read already.
        guard phase == .ready, library?.isStarting != true else { return }
        await library?.engine.enterForeground()
        try? await openSampleIfNeeded()
    }

    /// The widget shows the numbers of the last time the app was open.
    func leaveForeground() async { await library?.counts?.share() }

    /// Access can come and go while the app runs. What was on screen may be gone, so the user starts at Home.
    func accessChanged() async {
        // At launch access changes too, from not known to what it is. That must not undo what a link has opened.
        guard access != accessShown else { return }
        accessShown = access
        navigator.startOver()
        try? await openSampleIfNeeded()
    }

    /// Several things can need it at the same moment, and there is one for each run of the app.
    private func openSampleIfNeeded() async throws {
        guard !showsOwnLibrary, sample == nil else { return }
        let opening = openingSample ?? Task {
            defer { openingSample = nil }
            let opened = try await SampleLibrary.open()
            await opened.start()
            sample = opened
        }
        openingSample = opening
        try await opening.value
    }

    // MARK: Between the two libraries

    func tour(_ isTouring: Bool) async {
        navigator.startOver()
        self.isTouring = isTouring
        try? await openSampleIfNeeded()
    }

    /// The user tapped Continue. Only now does iOS ask for access.
    func askForAccess(sharesLibrary: Bool) async {
        // Stored first, so that the app does not ask again while the library is read.
        await library?.engine.setSharesLibrary(sharesLibrary)
        // Not at the end: by then the user may have begun another tour.
        isTouring = false
        await own.askForAccess()
        await library?.engine.enterForeground()
        // What the app had stored is erased when this turns out to be another library. Otherwise the answer stands, and
        // the user may have changed it since.
        guard let library, library.engine.status.value.app.sharesLibrary == nil else { return }
        await library.engine.setSharesLibrary(sharesLibrary)
    }

    /// Nobody has said whether a delete reaches other people. That can come up again long after the welcome screen,
    /// because the answer is erased with everything else the app has stored. It is asked wherever the user is, but not
    /// on top of something else.
    var needsSharedLibraryAnswer: Bool {
        guard showsOwnLibrary, let library, library.status.isReady, library.status.app.sharesLibrary == nil else {
            return false
        }
        return !showsWelcome && !navigator.isCovered && !navigator.hasSheet && library.override == nil
    }

    func chooseMore() { own.chooseMore() }

    // MARK: Links and Shortcuts

    /// `looktwice://months` and the like, as the widget has them.
    func open(_ link: URL) async {
        guard link.scheme == "looktwice", let name = link.host() else { return }
        if name == "coverage" {
            await open(.home, [.coverage])
        } else if let place = Place(rawValue: name) {
            await open(place)
        }
    }

    /// The one way in from outside the app. It opens a screen and does nothing else. A final review stays on top,
    /// with the list it shows.
    func open(_ place: Place, _ steps: [Step] = []) async {
        asked = (place, steps)
        await start()
        await accessChanged()
        goWhereAsked()
    }

    private func goWhereAsked() {
        guard phase == .ready, let (place, steps) = asked else { return }
        asked = nil
        // A place whose gate is closed is not there at all.
        guard session?.places(among: [place]).isEmpty == false else { return }
        navigator.go(to: place, steps)
    }

    /// What was shared last. The Shortcut that returns a count goes by it, so the app can stay closed.
    var sharedCounts: SharedCounts? { container?.counts }
}
