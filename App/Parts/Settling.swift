import SwiftUI

extension View {
    /// Holds taps off a view for a moment when it comes up, and once what it shows has moved. They were meant for what
    /// stood there before, and could reach a Delete now.
    func settles(after change: some Equatable = 0) -> some View { modifier(Settling(change: change)) }

    /// A layer that catches every tap. Switching the view off would take the focus of a keyboard away as well.
    fileprivate func catchesTaps(_ isOn: Bool) -> some View {
        overlay { if isOn { Color.clear.contentShape(.rect) } }
    }
}

private struct Settling<Change: Equatable>: ViewModifier {
    let change: Change
    /// How many moves are less than a moment old.
    @State private var moves = 0

    func body(content: Content) -> some View {
        content
            .catchesTaps(moves > 0)
            .onAppear(perform: hold)
            .onChange(of: change, hold)
    }

    /// Not in a `task`. The split view can say that a screen has gone just as it comes up, and its moment would be cut
    /// short.
    private func hold() {
        moves += 1
        Task {
            try? await Task.sleep(for: Taps.pause)
            moves -= 1
        }
    }
}
