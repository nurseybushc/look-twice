import SwiftUI

/// Nothing of the library is shown before unfinished work is settled.
struct LaunchView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // Outside of what it replaces: losing access takes the session on screen away in the same moment.
        screen.onChange(of: model.access) { Task { await model.accessChanged() } }
    }

    @ViewBuilder private var screen: some View {
        switch model.phase {
        case .opening:
            ProgressView()
        case .unreadable:
            ContentUnavailableView {
                Label("Look Twice can’t read its own records", systemImage: "externaldrive.badge.exclamationmark")
            } description: {
                Text("They say what was queued and what was sent, so nothing is shown or deleted without them. This can pass once the device is unlocked or has some space left.")
            } actions: {
                Button("Try again") { Task { await model.start() } }
            }
        case .ready:
            if let session = model.session {
                RootView()
                    .modifier(ReviewCover(session: session))
                    .environment(session)
                    .modifier(Questions(session: session))
                    // Another library is another set of screens. Nothing of one is left in the other.
                    .id(ObjectIdentifier(session))
                    .fullScreenCover(isPresented: Bindable(model).showsWelcome) { WelcomeScreen() }
            } else {
                ProgressView()
            }
        }
    }
}

/// What can come up on any screen: the line about what a tap did, the question about a protected item,
/// and in the sample library the stand-in for the question iOS asks.
struct Questions: ViewModifier {
    @Bindable var session: Session
    /// This copy is inside a cover. A screen under a cover can't show anything, so only one of them asks.
    var isOnCover = false
    @Environment(Navigator.self) private var navigator

    func body(content: Content) -> some View {
        let isInCharge = navigator.isCovered == isOnCover
        content
            .overlay(alignment: .bottom) {
                if isInCharge, let message = session.message {
                    MessageLine(message: message) { session.message = nil }
                        .id(message.id)
                        .transition(.opacity)
                }
            }
            .animation(.default, value: session.message)
            .alert(
                "Protected",
                isPresented: Binding { isInCharge && session.override != nil } set: { if !$0 { session.override = nil } },
                presenting: session.override
            ) { override in
                Button("Queue it", role: .destructive) { Task { await session.carryOut(override) } }
                Button("Keep it", role: .cancel) {}
            } message: { override in
                Text(override.protections.overrideQuestion)
            }
            .alert(
                "Delete \(session.samplePrompt?.count ?? 0) sample photos?",
                isPresented: Binding { isInCharge && session.samplePrompt?.count != nil } set: { _ in }
            ) {
                Button("Delete", role: .destructive) { session.samplePrompt?.answer(.delete) }
                Button("Don’t allow", role: .cancel) { session.samplePrompt?.answer(.dontAllow) }
            } message: {
                Text("With your own library, iOS asks here in its own words, and you can still say no.")
            }
    }
}
