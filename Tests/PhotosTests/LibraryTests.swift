import Foundation
import Testing

/// What only a real Photos library can show. CI runs these on a simulator with a seeded library, and a person on
/// a test device whose library holds nothing but fixture photos.
@Suite struct LibraryTests {
    @Test func theLibraryIsNotOneOfAMac() {
        #expect(!ProcessInfo.processInfo.isiOSAppOnMac, "A Mac's photo library is a real one.")
    }
}
