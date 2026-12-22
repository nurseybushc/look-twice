import LookTwiceCore
import SwiftUI

struct ListScreen: View {
    let place: Place
    @Environment(Session.self) private var session

    var body: some View {
        List {
            if let list = session.overview.lists[.videos] {
                ForEach(list.items, id: \.self) { id in
                    if let row = session.index.rows[id] { ItemRow(row: row, source: list.kind.source) }
                }
            }
            if let list = session.overview.lists[.screenshots] {
                ForEach(list.items, id: \.self) { id in
                    if let row = session.index.rows[id] { ItemRow(row: row, source: list.kind.source) }
                }
            }
        }
        .navigationTitle(place.name)
    }
}
