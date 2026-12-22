#if os(iOS)
import AVFoundation
import LookTwiceCore

extension MediaFacts {
    init(of movie: AVAsset) async throws {
        let (length, tags) = try await movie.load(.duration, .metadata)
        guard length.isNumeric, let picture = try await movie.loadTracks(withMediaType: .video).first else {
            throw ItemFileError.failed("This is not a video.")
        }
        let (size, transform, rate, formats, pictureTags) = try await picture.load(
            .naturalSize, .preferredTransform, .nominalFrameRate, .formatDescriptions, .metadata)
        let ranges = formats.map(DynamicRange.init)
        guard let range = ranges.first ?? nil, ranges.allSatisfy({ $0 == range }) else {
            throw ItemFileError.failed("A copy of this kind of video cannot be checked.")
        }
        // A video shot upright is stored on its side, with a transform that turns it.
        let shown = CGRect(origin: .zero, size: size).applying(transform)
        var channels: [Int] = []
        for sound in try await movie.loadTracks(withMediaType: .audio) {
            let format = try await sound.load(.formatDescriptions).first
            channels.append(Int(format?.audioStreamBasicDescription?.mChannelsPerFrame ?? 0))
        }
        self.init(
            duration: length.seconds, pixelWidth: Int(shown.width.rounded()), pixelHeight: Int(shown.height.rounded()),
            frameRate: Double(rate), dynamicRange: range, isHEVC: formats.allSatisfy(\.isHEVC), audioChannels: channels,
            cameraTags: try await Self.cameraTags(in: tags + pictureTags))
    }

    /// The camera's make and model, and what it noted about itself and its lens. AVFoundation names many of
    /// those tags only from iOS 26 on, but the files hold them on every version, each with `camera` in its name.
    private static func cameraTags(in metadata: [AVMetadataItem]) async throws -> [String: String] {
        var tags: [String: String] = [:]
        for item in metadata {
            let name: String
            switch (item.commonKey, item.identifier?.rawValue) {
            case (.commonKeyMake, _): name = "make"
            case (.commonKeyModel, _): name = "model"
            case (_, let identifier?) where identifier.contains(".camera."): name = identifier
            default: continue
            }
            tags[name] = try await item.load(.stringValue) ?? ""
        }
        return tags
    }
}

extension CMFormatDescription {
    fileprivate var isHEVC: Bool {
        [.hevc, .init(rawValue: kCMVideoCodecType_DolbyVisionHEVC)].contains(mediaSubType)
    }
}

extension MediaFacts.DynamicRange {
    /// nil for footage that is none of these: Log, which an export marks with other colors than it has, and
    /// RAW, which no smaller copy can hold.
    fileprivate init?(_ format: CMFormatDescription) {
        if format.extensions[.logTransferFunction] != nil { return nil }
        if [.proResRAW, .proResRAWHQ].contains(format.mediaSubType) { return nil }
        // Dolby Vision from an iPhone is HLG video with a Dolby Vision record beside it, so the record is
        // looked for first.
        let atoms = format.extensions[.sampleDescriptionExtensionAtoms]?.propertyListRepresentation as? [String: Any]
        let transfer = format.extensions[.transferFunction]
        if format.mediaSubType.rawValue == kCMVideoCodecType_DolbyVisionHEVC || atoms?["dvcC"] != nil
            || atoms?["dvvC"] != nil
        {
            self = .dolbyVision
        } else if transfer == .transferFunction(.itu_R_2100_HLG) {
            self = .hlg
        } else if transfer == .transferFunction(.smpte_ST_2084_PQ) {
            self = .hdr10
        } else {
            self = .standard
        }
    }
}
#endif
