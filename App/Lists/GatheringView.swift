import SwiftUI

/// In the place of a list or a month while the library is read. The largest items, or the first ones of a month, can
/// still be among the rest.
struct GatheringView: View {
    var body: some View { ReadingRow().padding().frame(maxWidth: 420) }
}
