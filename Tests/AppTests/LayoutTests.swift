import SwiftUI
import Testing

@testable import LookTwice

/// Tabs or a sidebar.
@Suite(.timeLimit(.minutes(5))) struct LayoutTests {
    /// A large iPhone is as wide as a small iPad when it lies on its side.
    @Test(arguments: [UserInterfaceSizeClass.compact, .regular])
    func aPhoneHasTabsWhicheverWayItIsHeld(width: UserInterfaceSizeClass) {
        #expect(RootView.hasTabs(width, on: .phone))
    }

    @Test(arguments: [UIUserInterfaceIdiom.pad, .mac])
    func aWindowElsewhereHasASidebarOnceItIsWide(device: UIUserInterfaceIdiom) {
        #expect(RootView.hasTabs(.compact, on: device))
        #expect(!RootView.hasTabs(.regular, on: device))
    }
}
