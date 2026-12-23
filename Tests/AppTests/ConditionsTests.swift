import LookTwicePhotos
import Testing
import UIKit

/// Scans and copy jobs run only while the app is on screen.
@Suite struct ConditionsTests {
    @Test(.timeLimit(.minutes(1))) func workStopsInTheBackgroundAndGoesOnAfterwards() async throws {
        let center = NotificationCenter(), conditions = DeviceConditions(center)
        var changes = conditions.updates().makeAsyncIterator()
        func next(_ isAllowed: Bool) async {
            while let now = await changes.next(isolation: #isolation), now != isAllowed {}
            #expect(conditions.allowsWork == isAllowed)
        }
        await next(true)
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        await next(false)
        center.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        await next(true)
    }
}
