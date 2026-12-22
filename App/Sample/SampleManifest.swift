import AVFoundation
import ImageIO
import LookTwiceCore
import LookTwiceFake
import UniformTypeIdentifiers

/// What the bundled files cannot say about themselves: when each was taken, what the user did with it,
/// and what Vision would find in it. The tour never runs Vision, so it looks the same on every device.
nonisolated struct SampleManifest: Decodable, Sendable {
    enum Kind: String, Decodable { case photo, livePhoto, raw, panorama, screenshot, video, screenRecording }

    struct Item: Decodable, Sendable {
        /// The bundled file. Its name without the extension is the item's identifier.
        let file: String
        var kind: Kind?
        /// The time on the wall clock, as in `2026-07-14T19:42:08`. An item can have none.
        var taken: String?
        /// The film of a Live Photo.
        var motion: String?
        /// The smaller version of a video, for the sample copy job.
        var smaller: String?
        var isFavorite: Bool?
        var isEdited: Bool?
        var burst: String?
        var isBurstPick: Bool?
        /// iOS reports no length for its files, as before iOS 27, so its size starts as an estimate.
        var hidesSize: Bool?
        var place: [Double]?
        var albums: [String]?
        /// Albums that take no new items.
        var closedAlbums: [String]?
        /// Where the photo sits on a line on which look-alikes are neighbors.
        var look: Double?
        var aesthetics: Double?
        var isUtility: Bool?
        /// The quality of each face in it.
        var faces: [Double]?

        var id: ItemID { ItemID((file as NSString).deletingPathExtension) }
    }

    let items: [Item]
    /// The threshold of each level, by its name. It fits the looks above, which are made up, on a scale of their own.
    var levels: [String: Double]?
    /// The same for the faces.
    var faceBandWidth: Double?

    /// What the tour offers in a build with these gates: the same features, and none that is closed there. A level that
    /// has no threshold here stays closed too.
    func gates(offering build: Gates) -> Gates {
        var gates = build
        for level in build.levels.keys { gates.levels[level] = levels?[level.rawValue] }
        if build.faceBandWidth != nil { gates.faceBandWidth = faceBandWidth }
        return gates
    }

    static func load(from bundle: Bundle = .main) throws -> SampleManifest {
        guard let url = bundle.url(forResource: "sample-library", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode(SampleManifest.self, from: Data(contentsOf: url))
    }
}

nonisolated extension SampleManifest.Item {
    /// The item as Photos would report it. Pixel size, length and duration are read from the bundled files.
    func entry(in bundle: Bundle = .main) async throws -> (item: LibraryItem, content: Data, placement: Placement) {
        let url = try bundle.sample(file)
        let content = try Data(contentsOf: url, options: .mappedIfSafe)
        let kind = kind ?? .photo
        let isVideo = kind == .video || kind == .screenRecording
        var width = 0
        var height = 0
        var duration = 0.0
        if isVideo {
            let film = AVURLAsset(url: url)
            duration = try await film.load(.duration).seconds
            if let track = try await film.loadTracks(withMediaType: .video).first {
                let size = try await track.load(.naturalSize)
                (width, height) = (Int(size.width), Int(size.height))
            }
        } else if let source = CGImageSourceCreateWithData(content as CFData, nil),
            let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        {
            width = facts[kCGImagePropertyPixelWidth] as? Int ?? 0
            height = facts[kCGImagePropertyPixelHeight] as? Int ?? 0
        }

        let type = UTType(filenameExtension: url.pathExtension)?.identifier ?? "public.data"
        var files = [
            LibraryFile(role: isVideo ? .video : .photo, name: file, type: type, byteCount: reported(content.count))
        ]
        if let motion {
            files.append(
                LibraryFile(
                    role: .pairedVideo, name: motion, type: "com.apple.quicktime-movie",
                    byteCount: reported(try Data(contentsOf: bundle.sample(motion), options: .mappedIfSafe).count)))
        }
        if kind == .raw {
            // A picture stands in for the RAW file, so the tour can show a pair without shipping one.
            files.append(LibraryFile(role: .alternatePhoto, name: "\(id).dng", type: "com.adobe.raw-image", isRAW: true))
        }

        let traits: LibraryItem.Traits =
            switch kind {
            case .livePhoto: .live
            case .panorama: .panorama
            case .screenshot: .screenshot
            case .screenRecording: .screenRecording
            case .photo, .raw, .video: []
            }
        let captured = taken.flatMap { try? Date($0, strategy: Self.wallClock) }
        let item = LibraryItem(
            id: id, media: isVideo ? .video : .photo, traits: traits, capturedAt: captured, modifiedAt: captured,
            contentChangedAt: isEdited == true ? captured : nil, pixelWidth: width, pixelHeight: height,
            duration: duration, isFavorite: isFavorite == true, isEdited: isEdited == true, burst: burst,
            isBurstPick: isBurstPick == true, files: files)
        return (item, content, placement)
    }

    var scores: ImageScores {
        ImageScores(aesthetics: aesthetics ?? 0, isUtility: isUtility == true, faces: faces ?? [])
    }

    private var placement: Placement {
        let open = (albums ?? []).map { Placement.Album(id: $0, title: $0, acceptsAdditions: true) }
        let closed = (closedAlbums ?? []).map { Placement.Album(id: $0, title: $0, acceptsAdditions: false) }
        let spot = place.flatMap { $0.count == 2 ? Placement.Place(latitude: $0[0], longitude: $0[1]) : nil }
        return Placement(place: spot, albums: Set(open + closed))
    }

    private func reported(_ length: Int) -> Int64? { hidesSize == true ? nil : Int64(length) }

    /// Sample photos were taken at the same hour wherever the tour runs.
    private static let wallClock = Date.ISO8601FormatStyle(timeZone: .current).year().month().day()
        .dateTimeSeparator(.standard).time(includingFractionalSeconds: false)
}

nonisolated extension Bundle {
    func sample(_ file: String) throws -> URL {
        guard let url = url(forResource: file, withExtension: nil) else { throw CocoaError(.fileNoSuchFile) }
        return url
    }
}
