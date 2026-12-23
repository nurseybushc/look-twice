import LookTwiceCore
import SwiftUI

extension Session {
    /// The group as it stands now. The overview may be a moment behind, so its place is only a first guess.
    func group(_ id: PhotoGroup.ID) -> PhotoGroup? {
        if let place = overview.groupPlaces[id], queue.groups.indices.contains(place), queue.groups[place].id == id {
            return queue.groups[place]
        }
        return queue.groups.first { $0.id == id }
    }

    func group(of item: ItemID) -> PhotoGroup? { queue.groups.first { $0.members.contains(item) } }

    /// The photos of a group that are in view. One may be gone before the photos are grouped again.
    func inView(_ group: PhotoGroup) -> [ItemID] { group.members.filter { index.rows[$0] != nil } }

    /// Whether some photos of a group have more pixels than others. One that is turned has as many.
    func differInPixels(_ group: PhotoGroup) -> Bool {
        Set(group.members.compactMap { index.rows[$0] }.map { $0.pixelWidth * $0.pixelHeight }).count > 1
    }

    /// Makes a photo the keeper, and says which decisions went with the earlier one.
    func makeKeeper(_ item: ItemID, in group: PhotoGroup) async {
        // What Photos is being asked about may be deleted already, so nothing is said about it.
        let against = group.members.filter {
            queue.decisions[$0]?.isGroupDecision == true && !queue.locks.unresolved.contains($0)
        }
        let isDone = await act { queue throws(DecisionRefusal) in try await queue.makeKeeper(item, in: group.id) }
        let kept = against.count { queue.decisions[$0] == nil }
        if isDone, kept > 0 { say("\(kept) photos left the queue. They were queued against the earlier keeper.") }
    }

    func keepAll(in group: PhotoGroup) async {
        let queued = group.members.filter { queue.decisions[$0] != nil }
        let isDone = await act { queue throws(DecisionRefusal) in try await queue.keepAll(in: group.id) }
        guard isDone else { return }
        let kept = queued.count { queue.decisions[$0] == nil }
        say((kept > 0 ? ["\(kept) photos left the queue."] : []) + ["The group is under Reviewed now."])
    }

    func moveBack(_ group: PhotoGroup) async {
        let isDone = await act { queue throws(DecisionRefusal) in try await queue.setReviewed(false, group.id) }
        if isDone { say("The group is under To review now.") }
    }

    /// Whether Queue the others would do anything in this group, and what to say about it.
    func others(of group: PhotoGroup) -> (canQueue: Bool, line: LocalizedStringResource?) {
        guard queue.decisions[group.keeper] == nil else { return (false, DecisionRefusal.keeperQueued.line) }
        let others = group.members.filter { $0 != group.keeper }.compactMap { index.rows[$0] }
        let queued = others.count { isQueued($0.id) }
        let canQueue = others.contains { row in
            let decision = queue.decisions[row.id]
            return locks(on: row).isEmpty && row.state.protections.isEmpty
                && (decision == nil || decision?.isGroupDecision == true && decision?.stale != nil)
        }
        if queued > 0 { return (canQueue, "\(queued) photos of this group are in the queue.") }
        if canQueue || others.isEmpty { return (canQueue, nil) }
        if group.isBurst, !queue.locks.allowsBursts { return (false, Lock.burstUntested.line) }
        return (false, "The others are protected, locked or need another look, so they are not queued together.")
    }
}

/// Queue the others and Keep all, for one group. A button that has nothing to do stays in its place, so that
/// a second tap never lands on the other one.
struct GroupButtons: View {
    let group: PhotoGroup
    /// Whether the user can see all of its photos here. What is not on screen is not queued from there.
    var showsAll = true
    /// Only where one group is on screen.
    var hasKeys = false

    @Environment(Session.self) private var session

    var body: some View {
        if showsAll {
            Button("Queue the others") { session.taps.take { await session.queueOthers(in: group) } }
                .disabled(!session.others(of: group).canQueue)
                .key(hasKeys ? .queueOthers : nil)
        }
        Button("Keep all") { session.taps.take { await session.keepAll(in: group) } }
            .key(hasKeys ? .keepAll : nil)
    }
}

/// Lists a reviewed group under To review again.
struct MoveBackButton: View {
    let group: PhotoGroup
    /// Only where one group is on screen.
    var hasKeys = false

    @Environment(Session.self) private var session

    var body: some View {
        if group.isReviewed {
            Button("Move back") { session.taps.take { await session.moveBack(group) } }
                .key(hasKeys ? .moveBack : nil)
        }
    }
}
