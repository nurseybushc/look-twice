import LookTwiceCore
import SwiftUI

/// Delete, or Keep once the item is in the queue, or both when it needs another look. The rows of the queue and the
/// month review have buttons of their own, because an answer takes the item away there.
struct DecisionButton: View {
    let row: AssetRow
    let source: DecisionSource
    /// Which of two pictures on the screen it belongs to.
    var side: LocalizedStringResource?
    /// Only where one item is on screen. In a list the keys would not say which row they mean.
    var hasKeys = false

    @Environment(Session.self) private var session
    @State private var taps = Taps()

    var body: some View {
        if session.canDelete(row) {
            Button("Delete", systemImage: "trash", role: .destructive) {
                taps.take { Task { await session.delete(row.id, from: source) } }
            }
            .key(hasKeys ? .delete : nil)
            .inputLabel("Delete", on: side)
        }
        if session.canKeep(row) {
            Button("Keep", systemImage: "arrow.uturn.backward") {
                taps.take { Task { await session.keep(row.id) } }
            }
            .key(hasKeys ? .keep : nil)
            .inputLabel("Keep", on: side)
        }
    }
}

extension View {
    /// Lets Voice Control tell two buttons with one name apart, where each belongs to one of two pictures.
    func inputLabel(_ name: LocalizedStringResource, on side: LocalizedStringResource?) -> some View {
        accessibilityInputLabels((side.map { [Text("\($0): \(name)")] } ?? []) + [Text(name)])
    }

    /// Makes a picture or a row one thing for VoiceOver and Voice Control: what it is, where it stands, and
    /// Delete and Keep as named actions.
    /// - Parameter open: what a tap does. One element for all of it passes no press on to a button inside. Without it
    ///   this is an `ItemViewer`, which is one element already.
    func item(
        _ row: AssetRow, from source: DecisionSource, saying more: String? = nil, open: (() -> Void)? = nil
    ) -> some View {
        modifier(ItemAccess(row: row, source: source, more: more, open: open))
    }
}

private struct ItemAccess: ViewModifier {
    let row: AssetRow
    let source: DecisionSource
    let more: String?
    let open: (() -> Void)?

    @Environment(Session.self) private var session

    func body(content: Content) -> some View {
        if let open {
            named(content.accessibilityElement(children: .ignore))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { open() }
        } else {
            // Another element would hide the actions that zoom the picture and move it.
            named(content)
        }
    }

    private func named(_ element: some View) -> some View {
        element
            .accessibilityLabel(row.spokenName)
            .accessibilityValue(row.spokenValue(Mark.all(for: row, in: session), more: [more].compactMap(\.self)))
            .accessibilityInputLabels([Text(row.spokenName), Text(row.typeName)])
            .accessibilityActions {
                if session.canKeep(row) {
                    Button("Keep") { Task { await session.keep(row.id) } }
                }
                if session.canDelete(row) {
                    Button("Delete") { Task { await session.delete(row.id, from: source) } }
                }
            }
    }
}
