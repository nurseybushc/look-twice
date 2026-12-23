import LookTwiceCore
import SwiftUI

/// Keeps a screen on its group while photos come, go and are grouped again. A group is named by its exact
/// members, so one photo more or less gives it another name.
struct FollowedGroup<Content: View>: View {
    /// The name the group was opened with.
    let id: PhotoGroup.ID
    /// Photos it was opened for. They still find it when it had another name by then.
    let photos: [ItemID]
    @ViewBuilder let content: (PhotoGroup) -> Content

    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator

    var body: some View {
        let group = group
        Group {
            if let group, session.present(in: group).count > 1 { content(group) } else { ChangedGroup() }
        }
        .onChange(of: group, initial: true) {
            guard let group else { return }
            let last = navigator.groupNow[id]
            navigator.groupNow[id] = group
            if let last, last.id != group.id { session.say("This group has changed. These are its photos now.") }
        }
    }

    /// Once its photos are grouped again, the group that holds most of them.
    private var group: PhotoGroup? {
        let last = navigator.groupNow[id]
        let members = Set(last?.members ?? photos)
        return session.group(last?.id ?? id)
            ?? session.queue.groups.first { $0.members.count(where: members.contains) * 2 > members.count }
    }
}

private struct ChangedGroup: View {
    @Environment(Session.self) private var session
    @Environment(Navigator.self) private var navigator
    @State private var isSaid = false

    var body: some View {
        ContentUnavailableView {
            Label("This group has changed", systemImage: "arrow.triangle.2.circlepath")
        } description: {
            Text("Its photos were grouped again, or some of them can’t be found any more.")
        } actions: {
            Button("Back to similar photos") { navigator.go(to: .similar) }
                .buttonStyle(.roomy)
                .controlSize(.large)
        }
        .onAppear {
            // Once, and not whenever the user comes back to its tab. A line there is about something else by then.
            guard !isSaid else { return }
            isSaid = true
            // An earlier line about the group is no longer true.
            session.message = nil
            AccessibilityNotification.Announcement(String(localized: "This group has changed")).post()
        }
    }
}
