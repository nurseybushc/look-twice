import LookTwiceCore
import SwiftUI

extension View {
    /// Keeps the screen on while a copy is written, whichever screen the user is on. A device that locks itself puts
    /// the app into the background. That ends the export, which then starts again from the beginning.
    ///
    /// This is the one place that switches the idle timer, off and on again.
    /// - Parameter library: the user's own, also while they look at the sample photos.
    func staysAwake(for library: Session?) -> some View { modifier(StaysAwake(library: library)) }
}

private struct StaysAwake: ViewModifier {
    let library: Session?
    @State private var isPaused = PauseLine.isPaused

    func body(content: Content) -> some View {
        let isOn = library?.isWritingCopy(isPaused: isPaused) ?? false
        content
            .onChange(of: isOn, initial: true) { UIApplication.shared.isIdleTimerDisabled = isOn }
            .onReceive(PauseLine.changes) { _ in isPaused = PauseLine.isPaused }
    }
}

extension Session {
    /// Whether the file of a copy is being written. Once it is on its way to Photos the app only waits, which can take
    /// any time.
    /// - Parameter isPaused: the device can't spare the power right now.
    func isWritingCopy(isPaused: Bool) -> Bool { !isPaused && copying?.step.canStop == true }
}
