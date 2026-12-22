import LookTwiceCore
import SwiftUI

/// The menu with every place of this build. An iPad and a Mac show it in the menu bar, and an iPad lists the keys while
/// Command is held down.
struct PlaceCommands: Commands {
    let model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .appSettings) { Items(model: model, places: [.settings]) }
        CommandMenu("Go") { Items(model: model, places: Place.allCases.filter { $0 != .settings }) }
    }

    /// A view, so that it follows the model.
    private struct Items: View {
        let model: AppModel
        let places: [Place]

        var body: some View {
            ForEach(model.commands(for: places), id: \.place) { place, key in
                // Not with `key(_:)`, which is for a button on a screen and goes by which screen is in front.
                Button { model.navigator.chosen = place } label: { Text(place.name) }.keyboardShortcut(key)
            }
            .disabled(!model.takesCommands)
        }
    }
}

extension AppModel {
    /// The places that this build offers, in the order of the sidebar, each with its key.
    func commands(for places: [Place]) -> [(place: Place, key: KeyboardShortcut)] {
        let offered = session?.places(among: places) ?? places
        return offered.enumerated().map { ($1, $1 == .settings ? .settings : .place($0 + 1)) }
    }

    /// A key must not change what is behind a question, a sheet or the final review.
    var takesCommands: Bool {
        guard phase == .ready, let session else { return false }
        return navigator.isClear && !showsWelcome && !session.isAsking
    }
}
