import LookTwiceCore
import SwiftUI

/// Which library is on screen, unless it is simply the user's own at full access.
struct LibraryBanner: View {
    @Environment(AppModel.self) private var model
    @Environment(Session.self) private var session

    var body: some View {
        if session.isSample {
            Section {
                Banner(title: "You are looking at sample photos", line: line, symbol: "photo.on.rectangle.angled") {
                    if model.access.reach > 0 { LeaveTourButton() } else { AccessButtons() }
                }
            }
        } else if model.access == .limited {
            Section {
                Banner(title: model.access.name, line: line, symbol: model.access.symbol) { AccessButtons() }
            }
        }
    }

    private var line: LocalizedStringResource {
        session.isSample && model.access.reach > 0
            ? "Nothing you do here touches your own photos."
            : model.access.line(offersCopies: model.ownGates.copyJobs)
    }
}

struct LeaveTourButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("Back to my photos") { Task { await model.tour(false) } }
    }
}

/// What the user can do about the access there is.
struct AccessButtons: View {
    @Environment(AppModel.self) private var model
    @State private var isExplaining = false

    var body: some View {
        switch model.access {
        case .notAsked:
            Button("Continue") { isExplaining = true }
                // Handed over by name: in the wide layout a cover gets nothing from the screen it belongs to.
                .fullScreenCover(isPresented: $isExplaining) {
                    WelcomeScreen(startsWithAccess: true).environment(model).environment(model.navigator)
                }
        case .limited:
            Button("Choose more photos") { model.chooseMore() }
            SystemSettingsButton()
        case .declined, .full:
            SystemSettingsButton()
        case .restricted:
            EmptyView()
        }
    }
}

/// Named in full, because this app has a screen called Settings too.
struct SystemSettingsButton: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button("Open the Settings app") {
            if let settings = URL(string: UIApplication.openSettingsURLString) { openURL(settings) }
        }
    }
}

nonisolated extension PhotosAccess {
    var name: LocalizedStringResource {
        switch self {
        case .notAsked: "Not asked yet"
        case .declined: "Photos access is off"
        case .restricted: "Not allowed on this device"
        case .limited: "Only the photos you chose"
        case .full: "Your whole library"
        }
    }

    var symbol: String {
        switch self {
        case .notAsked: "questionmark.circle"
        case .declined, .restricted: "hand.raised"
        case .limited: "checklist"
        case .full: "photo.on.rectangle.angled"
        }
    }

    /// - Parameter offersCopies: this version makes smaller copies, so it has to say where they went.
    func line(offersCopies: Bool) -> LocalizedStringResource {
        switch self {
        case .notAsked:
            "Nothing you do here touches your own photos. Continue when you want to review those."
        case .declined:
            "Your own photos are not shown. To change that, open the Settings app, go to Apps, Look Twice, Photos, and choose Limited Access or Full Access."
        case .restricted:
            "Your own photos are not shown. A restriction on this device, such as Screen Time, blocks access to Photos, and this app can’t change that. Whoever set it up can lift it. For Screen Time that is in the Settings app, under Screen Time, Content & Privacy Restrictions."
        case .limited:
            offersCopies
                ? "Everything here covers those photos and no others. Smaller copies are off, because iOS hides albums from this app."
                : "Everything here covers those photos and no others."
        case .full:
            "Hidden photos and shared albums stay out of view."
        }
    }
}
