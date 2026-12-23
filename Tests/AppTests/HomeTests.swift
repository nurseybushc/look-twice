import LookTwiceCore
import LookTwiceFake
import SwiftUI
import Testing

@testable import LookTwice

/// What Home and the welcome say about the state the app is in.
@Suite(.timeLimit(.minutes(5))) struct HomeTests {
    @Test func itSaysWhyNothingMoves() {
        for heat in [ProcessInfo.ThermalState.nominal, .fair] {
            #expect(DevicePower.reason(isLowOnPower: false, heat: heat) == nil)
            #expect(DevicePower.reason(isLowOnPower: true, heat: heat) != nil)
        }
        for heat in [ProcessInfo.ThermalState.serious, .critical] {
            #expect(DevicePower.reason(isLowOnPower: false, heat: heat) != nil)
        }
        let hot = DevicePower.reason(isLowOnPower: false, heat: .serious)
        #expect(hot != DevicePower.reason(isLowOnPower: true, heat: .nominal))
    }

    /// Nobody is asked for access for something this version does not do.
    @Test func theWelcomeNamesCopiesAndDeletesOnlyInABuildThatHasThem() {
        #expect(Purpose.all(.allClosed).map(\.symbol) == ["square.on.square"])
        var gates = Gates()
        gates.realDeletes = true
        #expect(Purpose.all(gates).map(\.symbol) == ["square.on.square", "trash"])
        gates.copyJobs = true
        #expect(Purpose.all(gates).count == 3)
    }
}
