import SwiftUI

@main
struct LookTwiceApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        // One window. Two could change decisions at the same time.
        WindowGroup {
            LaunchView()
                .environment(model)
                .environment(model.navigator)
                .task { await model.start() }
                .onOpenURL { model.open($0) }
                .onChange(of: phase) { if phase == .active { Task { await model.enterForeground() } } }
        }
    }
}

/// Nothing of the library is shown before unfinished work is settled.
private struct LaunchView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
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
                    .environment(session)
                    .modifier(Announcements(session: session))
                    // Another library is another set of screens. Nothing of one is left in the other.
                    .id(ObjectIdentifier(session))
                    .fullScreenCover(isPresented: Bindable(model).showsWelcome) { WelcomeScreen() }
            }
        }
    }
}

/// The question about a protected item, and the line about what a tap did. Every screen shares the two.
private struct Announcements: ViewModifier {
    @Bindable var session: Session

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message = session.message {
                    MessageLine(message: message) { session.message = nil }
                        .id(message.id)
                        .transition(.opacity)
                }
            }
            .animation(.default, value: session.message)
            .alert(
                "Protected", isPresented: Binding { session.override != nil } set: { if !$0 { session.override = nil } },
                presenting: session.override
            ) { override in
                Button("Queue it", role: .destructive) { Task { await session.carryOut(override) } }
                Button("Keep it", role: .cancel) {}
            } message: { override in
                Text(override.protections.overrideQuestion)
            }
    }
}
