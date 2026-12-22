import LookTwiceCore
import SwiftUI

/// Which library the screens show: the user's own while there is access to it, else the sample library.
@Observable
final class AppModel {
    enum Phase {
        case opening, ready
        /// The app's journals or store folder could not be read, so nothing may be reviewed or deleted.
        case unreadable
    }

    private(set) var phase = Phase.opening
    /// Exists at every access level, because a cut in access has to be settled before anything else.
    private(set) var library: Session?
    private var sample: Session?
    /// The user looks at the sample library although their own is open to the app.
    private(set) var isTouring = false
    let navigator = Navigator()

    var showsWelcome = !UserDefaults.standard.bool(forKey: "hasSeenWelcome") {
        didSet { UserDefaults.standard.set(!showsWelcome, forKey: "hasSeenWelcome") }
    }

    var session: Session? { showsOwnLibrary ? library : sample }
    var access: PhotosAccess { library?.status.access ?? .notAsked }
    private var showsOwnLibrary: Bool { access.reach > 0 && !isTouring }

    /// Opens the user's library first, whatever the access. That settles unfinished work and erases what
    /// can no longer be fetched.
    func start() async {
        phase = .opening
        do {
            if library == nil {
                let opened = try await Self.openLibrary()
                await opened?.start()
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

    /// Access can go while the app runs. Then the screens return to the sample library.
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
        guard let library else { return }
        await library.engine.setSharesLibrary(sharesLibrary)
        await Self.requestAccess()
        await library.engine.enterForeground()
        isTouring = false
    }

    // MARK: Links from the widget and Shortcuts

    /// `looktwice://months` and the like. A link opens a screen and does nothing else.
    func open(_ url: URL) {
        guard url.scheme == "looktwice", let place = url.host().flatMap(Place.init(rawValue:)),
            session?.places(among: [place]).isEmpty == false
        else { return }
        navigator.go(to: place)
    }
}

extension AppModel {
    // Filled in once the Photos adapters are here.
    static func openLibrary() async throws -> Session? { nil }
    static func requestAccess() async {}
}
