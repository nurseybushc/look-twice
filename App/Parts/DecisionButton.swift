import LookTwiceCore
import SwiftUI

/// Delete, or Keep once the item is in the queue, or both when it needs another look. Every screen uses this one,
/// so the two words mean the same everywhere. A locked item has a mark that says why there is no button.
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
        let locks = session.locks(on: row)
        if locks.isEmpty, !session.isQueued(row.id) {
            Button("Delete", systemImage: "trash", role: .destructive) {
                taps.take { Task { await session.delete(row.id, from: source) } }
            }
            .key(hasKeys ? .delete : nil)
            .inputLabel("Delete", on: side)
        }
        // An item in an open request may be gone already, so it can't be kept.
        if session.queue.decisions[row.id] != nil, !locks.contains(.unresolvedAttempt) {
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
            .accessibilityValue(value)
            .accessibilityInputLabels([Text(row.spokenName), Text(row.typeName)])
            .accessibilityActions {
                if session.queue.decisions[row.id] != nil, !session.locks(on: row).contains(.unresolvedAttempt) {
                    Button("Keep") { Task { await session.keep(row.id) } }
                }
                if !session.isQueued(row.id), session.locks(on: row).isEmpty {
                    Button("Delete") { Task { await session.delete(row.id, from: source) } }
                }
            }
    }

    private var value: String {
        let marks = Mark.all(for: row, in: session).map { String(localized: $0.name) }
        let length = row.media == .video ? row.spokenDuration : nil
        return (marks + [length, more].compactMap(\.self)).formatted(.list(type: .and, width: .narrow))
    }
}
