import Foundation

/// The file name that ties a copy to its original.
///
/// It is the only record of a pair that survives the store being lost, so the marker is fixed before the
/// first release and never changes. `IMG_0042.MOV` becomes `looktwice-copy--IMG_0042.MOV.mov`, or
/// `looktwice-copy-edited--IMG_0042.MOV.mov` when the original carried an edit.
public struct CopyName: Hashable, Sendable {
    public static let marker = "looktwice-copy--"
    public static let editedMarker = "looktwice-copy-edited--"
    /// The longest name the file system takes, in UTF-8 bytes.
    static let longest = 255

    /// The full file name of the original, extension included.
    public let original: String
    public let madeFromEdited: Bool

    /// Reads a file name. nil when it does not carry the marker.
    public init?(_ fileName: String) {
        let rest: Substring
        if fileName.hasPrefix(Self.marker) {
            rest = fileName.dropFirst(Self.marker.count)
            madeFromEdited = false
        } else if fileName.hasPrefix(Self.editedMarker) {
            rest = fileName.dropFirst(Self.editedMarker.count)
            madeFromEdited = true
        } else {
            return nil
        }
        guard let dot = rest.lastIndex(of: "."), dot != rest.startIndex else { return nil }
        original = String(rest[..<dot])
    }

    /// The name a new copy is saved under. nil when the original's name leaves no room for the marker.
    public static func make(original: String, isEdited: Bool, extension ext: String) -> String? {
        let name = (isEdited ? editedMarker : marker) + original + "." + ext
        return original.isEmpty || name.utf8.count > longest ? nil : name
    }
}
