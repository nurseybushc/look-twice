import Foundation

/// The folder that holds the store and both journals, and the names of the files in it.
///
/// It stays out of device backups, because an identifier from Photos means nothing on another device.
public struct DataFolder: Sendable {
    public let url: URL

    /// Makes the folder if it is not there, and marks it every time, because the system can drop the mark.
    /// - Parameter parent: Application Support in the app. The sample tour and the tests have a folder of their own.
    public init(in parent: URL) throws {
        var folder = parent.appending(component: "LookTwice", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        url = folder
    }

    public var store: URL { url.appending(component: "LookTwice.store") }
    public var attemptJournal: URL { url.appending(component: "attempts.journal") }
    public var copyJournal: URL { url.appending(component: "copies.journal") }
}
