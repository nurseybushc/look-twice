import SwiftUI

/// Nothing of the library is shown before unfinished work is settled.
struct LaunchView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // Outside of what it replaces: losing access takes the session on screen away in the same moment.
        screen.onChange(of: model.access) { Task { await model.accessChanged() } }
            .staysAwake(for: model.library)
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
                Button("Try again") { Task { await model.start() } }.buttonStyle(.roomy).controlSize(.large)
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
                    .sheet(isPresented: Binding { model.needsSharedLibraryAnswer } set: { _ in }) {
                        SharedLibrarySheet(engine: session.engine).environment(model.navigator)
                    }
            } else {
                ProgressView()
            }
        }
    }
}

/// What can be asked on any screen: whether to queue a protected item, and in the sample library the
/// stand-in for the question iOS asks.
struct Questions: ViewModifier {
    @Bindable var session: Session
    /// This copy is inside a cover. A screen under a cover can't show anything, so only one of them asks.
    var isOnCover = false
    @Environment(Navigator.self) private var navigator

    func body(content: Content) -> some View {
        // iOS drops an alert that is to come up over something else, or while that leaves. It would never be asked then,
        // and the app would go on waiting for the answer.
        let isInCharge = isOnCover
            ? session.review != nil : navigator.isClear && navigator.asking == nil && !navigator.asksForAccess
        // Not on the final review. Another one can take its place at any moment, when Photos answers about an earlier
        // list, and UIKit stops the app if an alert is just coming up on it.
        let asksAboutItem = isInCharge && !isOnCover && session.override != nil
        content
            .alert(
                "Protected",
                isPresented: Binding { asksAboutItem } set: { if !$0 { session.override = nil } },
                presenting: session.override
            ) { override in
                Button("Queue it", role: .destructive) { Task { await session.carryOut(override) } }
                // Not “Keep”, which is a decision of its own and takes an item out of the queue.
                Button("Cancel", role: .cancel) {}
            } message: { override in
                Text(session.question(override))
            }
            .alert(
                "Delete \(session.samplePrompt?.count ?? 0) sample items?",
                isPresented: Binding { isInCharge && session.samplePrompt?.count != nil } set: { _ in }
            ) {
                Button("Delete", role: .destructive) { session.samplePrompt?.answer(.delete) }
                Button("Don’t allow", role: .cancel) { session.samplePrompt?.answer(.dontAllow) }
            } message: {
                Text(session.aboutOwnDeletes)
            }
    }
}
