import SwiftUI

/// Says why nothing moves, when the device can't spare the power for it right now.
struct PauseLine: View {
    @Environment(Session.self) private var session

    var body: some View {
        if let line = session.pause { Label(line, systemImage: "pause.circle").font(.subheadline) }
    }
}

extension Session {
    /// Why the work in this library waits for the device. Nothing pauses the work on samples.
    var pause: LocalizedStringResource? { isSample ? nil : DevicePower.now.pause }
}

/// Whether the device can spare the power for the app's work. Core pauses a scan and an export under the same
/// conditions.
@Observable
final class DevicePower {
    static let now = DevicePower()
    private(set) var pause: LocalizedStringResource?

    private init() {
        // Before anything else: iOS reports a change of the heat only to an app that has read it before.
        read()
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.read() }
            }
        }
    }

    private func read() {
        let device = ProcessInfo.processInfo
        pause = Self.reason(isLowOnPower: device.isLowPowerModeEnabled, heat: device.thermalState)
    }

    static func reason(isLowOnPower: Bool, heat: ProcessInfo.ThermalState) -> LocalizedStringResource? {
        if isLowOnPower { return "Paused in Low Power Mode." }
        return heat.rawValue >= ProcessInfo.ThermalState.serious.rawValue
            ? "Paused until this device has cooled down." : nil
    }
}
