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
    /// The user looks at the sample library although their own is open to the app.
    private(set) var isTouring = false
    let navigator = Navigator()
    private let own: OwnLibrary

    var showsWelcome = !UserDefaults.standard.bool(forKey: "hasSeenWelcome") {
        didSet { UserDefaults.standard.set(!showsWelcome, forKey: "hasSeenWelcome") }
    }

    init(own: OwnLibrary) { self.own = own }

    var session: Session? { showsOwnLibrary ? library : sample }
    var access: PhotosAccess { library?.status.access ?? .notAsked }
    private var showsOwnLibrary: Bool { access.reach > 0 && !isTouring }

    /// Opens the user's library first, whatever the access. That settles unfinished work and erases what
    /// can no longer be fetched.
    func start() async {
        phase = .opening
        do {
            if library == nil {
                let opened = try await own.open()
                await opened.start()
                library = opened
            }
            try await openSampleIfNeeded()
            phase = .ready
        } catch {
            phase = .unreadable
        }
    }

    func enterForeground() async {
        guard phase == .ready else { return }
        await library?.engine.enterForeground()
        try? await openSampleIfNeeded()
    }

    /// Access can come and go while the app runs. What was on screen may be gone, so the user starts at Home.
    func accessChanged() async {
        navigator.go(to: .home)
        try? await openSampleIfNeeded()
    }

    private func openSampleIfNeeded() async throws {
        guard !showsOwnLibrary, sample == nil else { return }
        let opened = try await SampleLibrary.open()
        await opened.start()
        sample = opened
    }

    // MARK: Between the two libraries

    func tour(_ isTouring: Bool) async {
        navigator.go(to: .home)
        self.isTouring = isTouring
        try? await openSampleIfNeeded()
    }

    /// The user tapped Continue. Only now does iOS ask for access.
    func askForAccess(sharesLibrary: Bool) async {
        // Stored first, so that Home does not ask again while the library is read.
        await library?.engine.setSharesLibrary(sharesLibrary)
        await own.askForAccess()
        await library?.engine.enterForeground()
        // And once more, because what the app had stored is erased when this turns out to be another library.
        await library?.engine.setSharesLibrary(sharesLibrary)
        isTouring = false
    }

    func chooseMore() { own.chooseMore() }

    // MARK: Links from the widget and Shortcuts

    /// `looktwice://months` and the like. A link opens a screen and does nothing else.
    func open(_ url: URL) {
        guard url.scheme == "looktwice", let place = url.host().flatMap(Place.init(rawValue:)),
            session?.places(among: [place]).isEmpty == false
        else { return }
        navigator.go(to: place)
    }
}
