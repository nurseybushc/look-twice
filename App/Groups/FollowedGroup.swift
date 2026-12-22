import LookTwiceCore
import SwiftUI

/// Keeps a screen on its group while photos come, go and are grouped again. A group is named by its exact
/// members, so one photo more or less gives it another name.
struct FollowedGroup<Content: View>: View {
    let id: PhotoGroup.ID
    @ViewBuilder let content: (PhotoGroup) -> Content

    @Environment(Session.self) private var session
    @State private var latest: PhotoGroup?

    var body: some View {
        let group = session.group(latest?.id ?? id)
        Group {
            if let group, session.present(in: group).count > 1 {
                content(group)
            } else {
                ChangedGroup().onChange(of: session.queue.groups, initial: true) { follow() }
            }
        }
        .onChange(of: group, initial: true) { if let group { latest = group } }
    }

    /// Opens the group that holds most of the photos, if there is one.
    private func follow() {
        guard let latest, session.group(latest.id) == nil else { return }
        let members = Set(latest.members)
        let next = session.queue.groups.first { $0.members.count(where: members.contains) * 2 > members.count }
        if let next {
            self.latest = next
            session.say("This group has changed. These are its photos now.")
        } else {
            // Said by the screen itself, and no longer true of an earlier line.
            session.message = nil
            AccessibilityNotification.Announcement(String(localized: "This group has changed")).post()
        }
    }
}

private struct ChangedGroup: View {
    @Environment(Navigator.self) private var navigator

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
    }
}
