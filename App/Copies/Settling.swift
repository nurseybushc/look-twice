import SwiftUI

extension View {
    /// Holds taps off a view for a moment when it has just come up, and once what it shows has moved. They were meant
    /// for what stood there before.
    func settles(after change: some Equatable = 0) -> some View { modifier(Settling(change: change)) }
}

private struct Settling<Change: Equatable>: ViewModifier {
    let change: Change
    /// How many moves are less than a moment old.
    @State private var moves = 0

    func body(content: Content) -> some View {
        content
            // A layer that catches the tap. Switching the view off would take the focus of a keyboard away as well.
            .overlay { if moves > 0 { Color.clear.contentShape(.rect) } }
            .onChange(of: change, initial: true) {
                moves += 1
                // Not a `task`: a view that is told it has gone would never end its moment.
                Task {
                    try? await Task.sleep(for: Taps.pause)
                    moves -= 1
                }
            }
    }
}
