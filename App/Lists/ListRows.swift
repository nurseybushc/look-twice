import LookTwiceCore
import SwiftUI

/// The rows of one list while it is open. Items and sizes come in all the time, and a row that moved with each of them
/// would slip away under a finger, so the list is sorted anew only when it is opened again or Measure ends.
@Observable
final class ListRows {
    /// nil until the whole library was read. Of a part of it, the largest items could come last.
    private(set) var order: HeldOrder<ItemID>?
    /// The list was sorted anew a moment ago, or is now. A tap was meant for the row that stood there before.
    private(set) var isMoving = false

    func takeIn(_ now: [ItemID]) {
        var next = order ?? HeldOrder()
        next.take(now)
        order = next
    }

    /// Sorts by the sizes the engine has now. What the session shows is a moment behind the last ones.
    func sortAnew(_ kind: TriageList.Kind, in session: Session) async {
        isMoving = true
        defer { isMoving = false }
        let now = await Self.sorted(kind, session.engine.index.state.value.rows, gates: session.engine.gates)
        order = HeldOrder()
        takeIn(now)
        try? await Task.sleep(for: Taps.pause)
    }

    /// A large library takes longer than a frame.
    @concurrent private nonisolated static func sorted(
        _ kind: TriageList.Kind, _ rows: [ItemID: AssetRow], gates: Gates
    ) async -> [ItemID] {
        TriageList.all(rows: rows, gates: gates).first { $0.kind == kind }?.items ?? []
    }
}

/// Which rows are on screen, so that a new order can leave the user where they are.
final class VisibleRows {
    var showsTop = true
    private var items: Set<ItemID> = []

    func note(_ item: ItemID, isVisible: Bool) {
        if isVisible { items.insert(item) } else { items.remove(item) }
    }

    /// The uppermost row on screen, when the rows that stay have another order now. nil at the start of the list, which
    /// stays its start.
    func anchor(from before: [ItemID], to now: [ItemID]) -> ItemID? {
        let stay = before.filter(Set(now).contains)
        guard !showsTop, stay != now.filter(Set(before).contains) else { return nil }
        return stay.first(where: items.contains)
    }
}
