import LookTwiceCore
import SwiftUI

@main
struct LookTwiceApp: App {
    @State private var model = AppModel(own: .forThisRun)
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

extension OwnLibrary {
    /// Photos, except in a debug run that asks for a library in memory at some access level.
    fileprivate static var forThisRun: OwnLibrary {
        #if DEBUG
        if let access = ProcessInfo.processInfo.environment["OWN_LIBRARY"].flatMap(PhotosAccess.init(rawValue:)) {
            return .inMemory(access)
        }
        #endif
        return .photos
    }
}
