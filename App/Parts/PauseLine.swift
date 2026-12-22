import SwiftUI

/// Says why nothing moves, when the device can't spare the power for it right now.
struct PauseLine: View {
    @Environment(Session.self) private var session
    @State private var line = Self.reason

    var body: some View {
        Group {
            if let line, !session.isSample {
                Label {
                    Text(line)
                } icon: {
                    Image(systemName: "pause.circle")
                }.font(.subheadline)
            }
        }
        .onReceive(
            NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)
        ) { _ in line = Self.reason }
        .onReceive(
            NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification).receive(
                on: RunLoop.main)
        ) { _ in line = Self.reason }
    }

    private static var reason: LocalizedStringResource? {
        let device = ProcessInfo.processInfo
        return reason(isLowOnPower: device.isLowPowerModeEnabled, heat: device.thermalState)
    }

    /// The same conditions under which Core pauses a scan or an export.
    static func reason(isLowOnPower: Bool, heat: ProcessInfo.ThermalState) -> LocalizedStringResource? {
        if isLowOnPower { return "Paused in Low Power Mode." }
        return heat.rawValue >= ProcessInfo.ThermalState.serious.rawValue
            ? "Paused until this device has cooled down." : nil
    }
}
