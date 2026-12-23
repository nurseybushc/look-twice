import SwiftUI

/// Says why nothing moves, when the device can't spare the power for it right now.
struct PauseLine: View {
    @Environment(Session.self) private var session
    @State private var line = Self.current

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
        .onReceive(Self.changes) { _ in line = Self.current }
    }

    /// Whether the device can't spare the power for the app's work right now.
    static var isPaused: Bool { current != nil }
    /// Each time Low Power Mode or the heat of the device changes.
    static let changes = NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
        .merge(with: NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification))
        .receive(on: RunLoop.main)

    private static var current: LocalizedStringResource? {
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
