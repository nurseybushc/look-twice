import AppIntents
import LookTwiceCore
import SwiftUI

@main
struct LookTwiceApp: App {
    @State private var model: AppModel
    @Environment(\.scenePhase) private var phase

    init() {
        let model = AppModel(own: .forThisRun)
        _model = State(initialValue: model)
        // Here and not in a view, because a Shortcut can run before there is one, or without any.
        AppDependencyManager.shared.add(dependency: model)
    }

    var body: some Scene {
        // One window. Two could change decisions at the same time.
        WindowGroup {
            LaunchView()
                .environment(model)
                .environment(model.navigator)
                .task { await model.start() }
                .onOpenURL { link in Task { await model.open(link) } }
                .onChange(of: phase) {
                    let isActive = phase == .active
                    Task { if isActive { await model.enterForeground() } else { await model.leaveForeground() } }
                }
                #if DEBUG
                .preferredColorScheme(.forThisRun)
                #endif
        }
        .commands { PlaceCommands(model: model) }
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

#if DEBUG
extension ColorScheme {
    /// The one that a test asks for. XCTest has a setting for the whole simulator, but the apps on iOS 27 ignore it.
    fileprivate static var forThisRun: ColorScheme? {
        switch ProcessInfo.processInfo.environment["COLORS"] {
        case "light": .light
        case "dark": .dark
        default: nil
        }
    }
}
#endif
