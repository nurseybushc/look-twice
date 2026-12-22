import XCTest

/// Every screen at every level of access, with all gates open and with all of them closed. Where something is not
/// offered, the screen says so. Each test takes one combination on an iPhone and another one on an iPad. The sample
/// photos with open gates are what `ScreenTests` and `DoubledWordsTests` go through.
final class AccessTests: AppTestCase {
    func testAnOwnLibraryWithOpenGates() { goEverywhere(isPad ? .full : .limited, gatesAreOpen: true) }
    func testAnOwnLibraryWithClosedGates() { goEverywhere(isPad ? .limited : .full, gatesAreOpen: false) }
    func testTheSamplePhotosWithClosedGates() { goEverywhere(isPad ? .declined : .notAsked, gatesAreOpen: false) }

    /// Nobody can lift such a restriction from here, so the app offers no way to the Settings app either.
    func testAccessThatTheDeviceForbids() {
        open(.restricted)
        let banner = find("You are looking at sample photos", within: 60)
        XCTAssertTrue(banner.label.contains("such as Screen Time, blocks access to Photos"), banner.label)
        XCTAssertFalse(app.buttons.matching(named("Open the Settings app")).firstMatch.exists)
        for (place, words) in words(.restricted, true) {
            go(to: place)
            find(words)
        }
        keep("Settings under a restriction")
    }

    private func goEverywhere(_ access: Access, gatesAreOpen: Bool) {
        let isOwn = access == .limited || access == .full
        open(access, gatesAreOpen: gatesAreOpen, showsWelcome: access == .notAsked)
        if access == .notAsked { tap("Try with sample photos", within: 60) }
        if isOwn {
            tap("Yes", within: 60)
            tap("Continue")
        }
        find("Home", within: 60)
        if let banner = banner(access) { find(banner) }

        for (place, words) in words(access, gatesAreOpen) {
            go(to: place)
            find(words)
            keep(place.title)
        }
        // The numbers are there in every build, because photos are compared whichever levels are offered.
        go(to: .home)
        tap(gatesAreOpen ? "Photos compared" : "Look-alike groups are switched off")
        find("What this means")
        keep("Compared photos")
        if gatesAreOpen, access == .full { makeACopy() }

        go(to: .similar)
        tap(gatesAreOpen ? "Photo" : "Burst photo")
        find(gatesAreOpen ? "Delete" : "Burst photos can’t be deleted in this version.")
        keep("A group")
        tap("Compare")
        find("Second picture: next photo")
        back()

        go(to: .months)
        tap("January")
        tap("Delete")
        find("1 item queued for deletion")
        tap("Open the delete queue")
        tap("Photo")
        find("Date")
        back()
        tap("review")
        find("This list removes every photo and video from January 2026 that this app can see.")
        readToTheEnd()
        // Whoever may share a library has to tick what that means. For iOS a tick is a switch.
        if isOwn { app.switches.matching(NSPredicate(format: "value == 'Not ticked'")).firstMatch.tap() }
        tap("Confirm")
        if !isOwn { answer("Delete") }
        if isOwn {
            find("Removed 1 photo from your library")
            find("What you removed may still take up space")
        } else {
            find("Removed 1 photo")
            find("This was a sample photo. Nothing in your own library was touched.")
        }
        tap("Done")
        find("Home")
    }

    /// Copies need the whole library, so this is the only access at which a real one is made.
    private func makeACopy() {
        go(to: .copies)
        tap("Make smaller copies")
        tap("Video")
        tap("continue")
        tap("make")
        find("Ready to compare", within: 60)
        keep("Smaller copies")
        tap("Video")
        find("Original and copy")
        keep("Original and copy")
    }

    /// Whose photos these are, on Home. Nothing has to be said about a whole library.
    private func banner(_ access: Access) -> String? {
        switch access {
        case .notAsked, .declined, .restricted: "You are looking at sample photos"
        case .limited: "Only the photos you chose"
        case .full: nil
        }
    }

    /// What each place shows, or why it does not.
    private func words(_ access: Access, _ gatesAreOpen: Bool) -> [(Place, String)] {
        let always: [(Place, String)] = [
            (.months, "August"), (.videos, "Delete"), (.screenRecordings, "Delete"), (.screenshots, "Delete"),
            (.livePhotos, "Delete"), (.queue, "Nothing is queued"),
        ]
        if gatesAreOpen {
            return always + [
                (.home, "Photos compared"), (.similar, "Queue the others"), (.utility, "Delete"),
                (.copies, access == .limited ? "Your whole library is needed" : "No smaller copies yet"),
                (.settings, "Look-alike groups"),
            ]
        }
        return always + [
            (.home, "Look-alike groups are switched off"),
            (.similar, "Look-alike photos are not grouped in this version. Bursts are listed."),
            (.settings, "Left out of this version"),
        ]
    }
}
