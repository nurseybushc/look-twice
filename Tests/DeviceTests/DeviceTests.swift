import Foundation
import Testing

#if targetEnvironment(simulator)
#error("The device tests need a test device and a person. Use the scheme LookTwice for a simulator.")
#endif

/// What only a real device can settle. A person runs these, on a test device whose library holds nothing but
/// fixture photos. CI only compiles them.
@Suite struct DeviceTests {
    @Test func theDeviceIsNotAMac() {
        #expect(!ProcessInfo.processInfo.isiOSAppOnMac, "A Mac's photo library is a real one.")
    }
}
