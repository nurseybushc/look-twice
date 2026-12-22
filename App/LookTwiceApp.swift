import SwiftUI

@main
struct LookTwiceApp: App {
    @State private var model = AppModel(own: .photos)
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
