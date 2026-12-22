import SwiftUI
import Testing

@testable import LookTwice

/// The buttons of the app with Increase Contrast.
@Suite(.enabled { await OnScreen.isPossible }, .timeLimit(.minutes(5))) struct RoomyButtonTests {
    /// Apple asks for 4.5 to 1.
    @Test(arguments: [UIUserInterfaceStyle.light, .dark], [ButtonRole?.none, .destructive])
    func aLabelStandsOutFromWhatIsBehindIt(style: UIUserInterfaceStyle, role: ButtonRole?) async throws {
        for isProminent in [false, true] {
            // The letter is a solid block, so the middle of the window has the color of the label.
            let button = Button("\u{2588}", role: role) {}.buttonStyle(.roomy(prominent: isProminent, wide: true))
            let screen = try await OnScreen(button.frame(maxHeight: .infinity).ignoresSafeArea())
            defer { screen.close() }
            screen.window.traitOverrides.accessibilityContrast = .high
            screen.window.traitOverrides.userInterfaceStyle = style
            try await screen.untilDrawn()
            let picture = screen.picture()
            let label = picture[picture.width / 2, picture.height / 2]
            let fill = picture[picture.width / 4, picture.height / 2]
            #expect(contrast(label, fill) >= 4.5, "\(isProminent ? "prominent" : "plain")")
        }
    }

    /// As WCAG defines it.
    private func contrast(_ one: [Double], _ other: [Double]) -> Double {
        func light(_ color: [Double]) -> Double {
            zip([0.2126, 0.7152, 0.0722], color).reduce(0) { sum, part in
                sum + part.0 * (part.1 <= 0.04045 ? part.1 / 12.92 : pow((part.1 + 0.055) / 1.055, 2.4))
            }
        }
        return (max(light(one), light(other)) + 0.05) / (min(light(one), light(other)) + 0.05)
    }
}
