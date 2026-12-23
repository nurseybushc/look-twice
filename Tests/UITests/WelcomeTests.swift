import XCTest

/// What the last step of the welcome says before the app uses the user's photos.
final class WelcomeTests: AppTestCase {
    func testItSaysThatIOSAsksNext() {
        goToTheLastStep(.notAsked)
        find("iOS asks next whether this app may use your photos. With them, the app can:")
        find("You can choose only some photos. Then the app sees those and no others.")
        promisesNothingThatIsSwitchedOff()
    }

    /// iOS asks only once. The app can have been closed after that and before the end of the welcome.
    func testItDoesNotSaySoOnceIOSHasAsked() {
        goToTheLastStep(.declined)
        find("With your photos, the app can:")
        waitUntilGone("iOS asks next whether this app may use your photos. With them, the app can:")
        waitUntilGone("You can choose only some photos. Then the app sees those and no others.")
        promisesNothingThatIsSwitchedOff()
    }

    /// Whoever began with the sample photos gets there from the banner over them.
    func testItComesUpFromTheSamplePhotosToo() {
        open(.notAsked, gatesAreOpen: false, showsWelcome: true)
        tap("Try with sample photos", within: 60)
        find("You are looking at sample photos", within: 60)
        tap("Continue")
        find("iOS asks next whether this app may use your photos. With them, the app can:")
    }

    private func goToTheLastStep(_ access: Access) {
        open(access, gatesAreOpen: false, showsWelcome: true)
        tap("Continue", within: 60)
    }

    private func promisesNothingThatIsSwitchedOff() {
        find("show you similar photos and large videos")
        waitUntilGone("save the smaller copies you ask for")
        waitUntilGone("delete what you confirm")
    }
}
