import LookTwiceCore
import LookTwicePhotos
import LookTwiceStore
import PhotosUI
import SwiftUI
#if REAL_DELETES
import PhotosDeleteAdapter
#endif

extension OwnLibrary {
    /// The library of the Photos app.
    static var photos: OwnLibrary {
        OwnLibrary {
            Session(engine: try await makeEngine(), media: PhotoKitImages())
        } askForAccess: {
            _ = await PhotosAccess.request()
        } chooseMore: {
            // Photos has this sheet for UIKit only.
            let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            guard var top = windows.first?.rootViewController else { return }
            while let next = top.presentedViewController { top = next }
            PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: top)
        }
    }

    /// Opens the store and the journals, away from the main thread.
    @concurrent nonisolated private static func makeEngine() async throws -> ReviewEngine {
        #if REAL_DELETES
        let deleter = PhotoKitDeleter()
        #else
        // The gate for real deletes is closed, so this build has no code that could delete a photo.
        let deleter: (any PhotoDeleter)? = nil
        #endif
        let folder = try DataFolder(in: .applicationSupportDirectory)
        var parts = ReviewEngine.Parts(
            library: PhotoKitLibrary(), deleter: deleter, saver: PhotoKitCopySaver(), exporter: MediaExporter(),
            files: PhotoKitFiles(), analyzer: VisionAnalyzer(), store: try SwiftDataStore(file: folder.store),
            attemptJournal: FileJournal(file: folder.attemptJournal), copyJournal: FileJournal(file: folder.copyJournal),
            gates: Gates(builtIn: Bundle.main.url(forResource: "Gates", withExtension: "json")),
            workspace: .temporaryDirectory.appending(component: "copies", directoryHint: .isDirectory))
        parts.conditions = DeviceConditions()
        parts.freeSpace = DeviceConditions.freeSpace
        #if DEBUG
        await TestRun.prepare(&parts)
        #endif
        return try await ReviewEngine(parts)
    }
}

extension PhotoKitImages: ItemMedia {}
