import Foundation
import SwiftData

/// The layout of the store's file. A file names the version it was written with, so this one never changes again. A
/// new layout gets a version of its own.
enum StoreSchema1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] { [StoredRecord.self] }

    /// One row, group, decision, photo's distances or app state, as JSON.
    ///
    /// The app reads every record at launch and looks things up in memory, so nothing here is searched by content and
    /// one index is enough. In JSON, a type can gain an optional field without a new layout, and a record that cannot
    /// be read is lost by itself.
    @Model final class StoredRecord {
        var kind: String
        /// The kind and the identifier, since an item can have a record of several kinds.
        @Attribute(.unique) var key: String
        var json: Data

        init(kind: String, key: String, json: Data) {
            self.kind = kind
            self.key = key
            self.json = json
        }
    }
}
