#if os(iOS)
import LookTwiceCore
import Synchronization
import UIKit

/// Whether the device can spare the power for a scan or an export, and how much room it has for a copy.
public final class DeviceConditions: NSObject, WorkConditions {
    private let isInForeground = Mutex(false)
    private let allowed = Broadcast(false)
    private let center: NotificationCenter

    /// - Parameter center: a test posts to one of its own.
    public init(_ center: NotificationCenter = .default) {
        self.center = center
        super.init()
        observe(UIApplication.didBecomeActiveNotification, #selector(cameForward))
        observe(UIApplication.didEnterBackgroundNotification, #selector(wentBack))
        observe(.NSProcessInfoPowerStateDidChange, #selector(powerChanged))
        // iOS reports a change of the thermal state only to an app that has read it before.
        _ = ProcessInfo.processInfo.thermalState
        observe(ProcessInfo.thermalStateDidChangeNotification, #selector(powerChanged))
        // The app may be up already, and iOS may also have launched it in the background.
        Task { @MainActor in
            if UIApplication.shared.applicationState != .background { cameForward() }
        }
    }

    public var allowsWork: Bool { allowed.value }
    public func updates() -> AsyncStream<Bool> { allowed.values() }

    /// The room iOS would make for a file the user asked for. That counts what it can clear by itself.
    public static func freeSpace() -> Int64? {
        let home = URL(filePath: NSHomeDirectory())
        let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    private func observe(_ name: Notification.Name, _ react: Selector) {
        center.addObserver(self, selector: react, name: name, object: nil)
    }

    @objc private func cameForward() { update(isInForeground: true) }
    @objc private func wentBack() { update(isInForeground: false) }
    @objc private func powerChanged() { update() }

    /// iOS posts these notifications on several threads. Reading the state and sending it on is one step
    /// under the lock, so what was sent last is always the state as it is.
    private func update(isInForeground new: Bool? = nil) {
        isInForeground.withLock { isInForeground in
            if let new { isInForeground = new }
            let device = ProcessInfo.processInfo
            let isCool = device.thermalState == .nominal || device.thermalState == .fair
            let allows = isInForeground && isCool && !device.isLowPowerModeEnabled
            if allows != allowed.value { allowed.send(allows) }
        }
    }
}
#endif
