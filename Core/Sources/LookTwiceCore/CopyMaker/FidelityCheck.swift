import Foundation

/// The fidelity table: each property a copy has to keep, compared in one place.
enum FidelityCheck {
    // MARK: On the file, before anything is saved

    static func video(_ kind: CopyKind, original: MediaFacts, copy: MediaFacts) -> [CopyFault] {
        var faults: [CopyFault] = []
        if abs(original.duration - copy.duration) > FidelityTolerance.duration { faults.append(.duration) }
        if !hasRightSize(kind, original, copy) { faults.append(.pixelSize) }
        if abs(original.frameRate - copy.frameRate) > FidelityTolerance.frameRate { faults.append(.frameRate) }
        if original.dynamicRange != copy.dynamicRange { faults.append(.hdr) }
        if original.audioChannels != copy.audioChannels { faults.append(.audio) }
        if original.cameraTags.contains(where: { copy.cameraTags[$0.key] != $0.value }) { faults.append(.cameraTags) }
        return faults
    }

    /// A copy at its own size keeps every pixel. A 1080p copy keeps the shape and fits the smaller frame.
    private static func hasRightSize(_ kind: CopyKind, _ original: MediaFacts, _ copy: MediaFacts) -> Bool {
        let from = (original.pixelWidth, original.pixelHeight), to = (copy.pixelWidth, copy.pixelHeight)
        guard kind == .video1080 else { return from == to }
        let scale = min(
            Double(FixedValues.hdLongEdge) / Double(max(from.0, from.1, 1)),
            Double(FixedValues.hdShortEdge) / Double(max(min(from.0, from.1), 1)))
        // Encoders round each side to an even number.
        func fits(_ side: Int, _ whole: Int) -> Bool { abs(Double(side) - Double(whole) * scale) <= 2 }
        return scale < 1 && fits(to.0, from.0) && fits(to.1, from.1)
    }

    static func isSmallEnough(_ copy: Int64, original: Int64) -> Bool {
        Double(copy) <= Double(original) * (1 - StartingValues.minimumVideoSaving)
    }

    // MARK: In the library, after saving

    /// Everything but the content of the saved file, which has to be read to be compared.
    /// - Parameter albums: whether albums can be seen at all, which takes full access.
    static func saved(
        _ copy: LibraryItem, named name: String, of original: LibraryItem, placements: [ItemID: Placement],
        albums: Bool = true
    ) -> [CopyFault] {
        var faults: [CopyFault] = []
        if !(copy.sharesDate(with: original) || (copy.capturedAt == nil && original.capturedAt == nil)) {
            faults.append(.date)
        }
        let from = placements[original.id] ?? Placement(), to = placements[copy.id] ?? Placement()
        if !isSame(from.place, to.place) { faults.append(.place) }
        if copy.isFavorite != original.isFavorite { faults.append(.favorite) }
        if albums {
            let expected = Set(from.albums.filter(\.acceptsAdditions).map(\.id))
            if !expected.isSubset(of: to.albums.map(\.id)) { faults.append(.albums) }
        }
        if copy.media == .photo {
            if (copy.pixelWidth, copy.pixelHeight) != (original.pixelWidth, original.pixelHeight) {
                faults.append(.stillSize)
            }
            let flags: LibraryItem.Traits = [.hdr, .depth]
            if copy.traits.intersection(flags) != original.traits.intersection(flags) { faults.append(.stillFlags) }
        }
        if copy.fileName != name { faults.append(.fileName) }
        return faults
    }

    private static func isSame(_ a: Placement.Place?, _ b: Placement.Place?) -> Bool {
        guard let a, let b else { return a == nil && b == nil }
        return abs(a.latitude - b.latitude) <= FidelityTolerance.degrees
            && abs(a.longitude - b.longitude) <= FidelityTolerance.degrees
    }
}
