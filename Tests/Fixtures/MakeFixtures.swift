// Makes the photos and videos that the tests on a real library look for:
//
//     swift Tests/Fixtures/MakeFixtures.swift SampleLibrary FOLDER [COUNT]
//
// They are the pictures of the sample library with what a camera writes into its files and the sample library keeps in
// a list instead: when and where each was taken, which frames are one burst, and what is a screenshot. Two RAW files
// and a video with the data rate of a camera come on top. Every name starts with `fixture-`, which is how the tests
// know a fixture from somebody's own photo. A COUNT makes that many photos instead, for the test of a large library.
import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Samples: Decodable {
    struct Item: Decodable {
        let file: String
        var kind: String?
        /// The time on the wall clock, as in `2026-07-14T19:42:08`.
        var taken: String?
        var motion: String?
        var burst: String?
        var place: [Double]?

        var stem: String { "fixture-" + (file as NSString).deletingPathExtension }
        /// The same time, as a picture holds it.
        var exifDate: String? {
            taken?.replacingOccurrences(of: "-", with: ":").replacingOccurrences(of: "T", with: " ")
        }
    }

    let items: [Item]
}

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

// MARK: Pictures

/// What Photos goes by, as far as anyone outside Apple knows. Only the date and the burst are certain.
func properties(of item: Samples.Item) -> [CFString: Any] {
    var exif: [CFString: Any] = [:]
    if let date = item.exifDate {
        exif[kCGImagePropertyExifDateTimeOriginal] = date
        exif[kCGImagePropertyExifOffsetTimeOriginal] = "+00:00"
    }
    if item.kind == "screenshot" { exif[kCGImagePropertyExifUserComment] = "Screenshot" }
    if item.kind == "panorama" { exif[kCGImagePropertyExifCustomRendered] = 6 }
    var all: [CFString: Any] = [kCGImagePropertyExifDictionary: exif]
    if let place = item.place {
        all[kCGImagePropertyGPSDictionary] = [
            kCGImagePropertyGPSLatitude: abs(place[0]), kCGImagePropertyGPSLatitudeRef: place[0] < 0 ? "S" : "N",
            kCGImagePropertyGPSLongitude: abs(place[1]), kCGImagePropertyGPSLongitudeRef: place[1] < 0 ? "W" : "E",
        ]
    }
    // Any identifier will do, as long as the frames of one burst share it.
    if item.burst != nil { all[kCGImagePropertyMakerAppleDictionary] = ["11": "4B1D2F6A-93C7-4E58-8A0E-6D5F1C2B7A90"] }
    return all
}

/// Copies a picture and writes these properties into it. The pixels stay as they are where ImageIO can do that: in
/// a PNG, and in a HEIC that gets nothing but a date. Everything else becomes a JPEG, which any Mac can write.
func makePicture(_ item: Samples.Item, from source: URL, in folder: URL) throws {
    guard let picture = CGImageSourceCreateWithURL(source as CFURL, nil), let type = CGImageSourceGetType(picture)
    else {
        throw Failure("\(source.lastPathComponent) is no picture.")
    }
    let new = properties(of: item)
    let isDateEnough = item.place == nil && item.burst == nil && item.kind != "panorama" && item.kind != "raw"
    let isKept = isDateEnough || type as String == UTType.png.identifier
    let file = folder.appending(component: item.stem + "." + (isKept ? source.pathExtension : "jpg"))
    let written = isKept ? type : UTType.jpeg.identifier as CFString
    guard let target = CGImageDestinationCreateWithURL(file as CFURL, written, 1, nil) else {
        throw Failure("\(file.lastPathComponent) cannot be written.")
    }
    if isKept {
        let metadata = CGImageSourceCopyMetadataAtIndex(picture, 0, nil).flatMap(CGImageMetadataCreateMutableCopy)
            ?? CGImageMetadataCreateMutable()
        for case (let kind, let values as [CFString: Any]) in new {
            for (key, value) in values {
                CGImageMetadataSetValueMatchingImageProperty(metadata, kind, key, value as CFTypeRef)
            }
        }
        let options = [kCGImageDestinationMetadata: metadata, kCGImageDestinationMergeMetadata: true] as CFDictionary
        guard CGImageDestinationCopyImageSource(target, picture, options, nil) else {
            throw Failure("\(file.lastPathComponent) cannot be written.")
        }
    } else {
        // What ties the still of a Live Photo to its film stays in the picture by itself.
        CGImageDestinationAddImageFromSource(target, picture, 0, new as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw Failure("\(file.lastPathComponent) cannot be written.") }
    }
}

// MARK: Videos

/// When and where a video was taken.
func tags(of item: Samples.Item) -> [AVMetadataItem] {
    var tags: [(AVMetadataIdentifier, String)] = []
    if let taken = item.taken { tags.append((.quickTimeMetadataCreationDate, taken + "+0000")) }
    if let place = item.place {
        tags.append((.quickTimeMetadataLocationISO6709, String(format: "%+08.4f%+09.4f/", place[0], place[1])))
    }
    if item.kind == "screenRecording" { tags.append((.quickTimeMetadataAuthor, "ReplayKitRecording")) }
    return tags.map { identifier, value in
        let tag = AVMutableMetadataItem()
        tag.identifier = identifier
        tag.dataType = kCMMetadataBaseDataType_UTF8 as String
        tag.value = value as NSString
        return tag
    }
}

/// Copies a video as it is, and writes its tags into the copy.
func makeVideo(_ item: Samples.Item, from source: URL, in folder: URL) async throws {
    let movie = AVURLAsset(url: source)
    guard let session = AVAssetExportSession(asset: movie, presetName: AVAssetExportPresetPassthrough) else {
        throw Failure("\(item.file) cannot be copied.")
    }
    session.metadata = tags(of: item)
    try await session.export(to: folder.appending(component: item.stem + ".mov"), as: .mov)
}

/// Three seconds of a video, with the room for every frame that a camera takes. The drawn videos of the sample library
/// are so small that any new copy of them is larger, and then the app saves none.
func makeCameraVideo(_ item: Samples.Item, from source: URL, in folder: URL) async throws {
    let movie = AVURLAsset(url: source)
    guard let video = try await movie.loadTracks(withMediaType: .video).first,
        let sound = try await movie.loadTracks(withMediaType: .audio).first
    else { throw Failure("\(source.lastPathComponent) has no picture or no sound.") }
    let size = try await video.load(.naturalSize)
    let reader = try AVAssetReader(asset: movie)
    reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(value: 3, timescale: 1))
    let writer = try AVAssetWriter(url: folder.appending(component: item.stem + ".mov"), fileType: .mov)
    writer.metadata = tags(of: item)
    let frames = reader.outputProvider(
        for: AVAssetReaderTrackOutput(
            track: video,
            outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            ]))
    let frameTrack = writer.inputReceiver(
        for: AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
                AVVideoCompressionPropertiesKey: [
                    AVVideoMaxKeyFrameIntervalKey: 1, AVVideoAverageBitRateKey: 40_000_000,
                ],
            ]))
    let samples = reader.outputProvider(for: AVAssetReaderTrackOutput(track: sound, outputSettings: nil))
    let sampleTrack = writer.inputReceiver(
        for: AVAssetWriterInput(
            mediaType: .audio, outputSettings: nil, sourceFormatHint: try await sound.load(.formatDescriptions).first))
    try writer.start()
    try reader.start()
    writer.startSession(atSourceTime: .zero)
    // Side by side, since the file takes turns between its tracks.
    async let isPictureDone: Void = pass(frames, to: frameTrack)
    async let isSoundDone: Void = pass(samples, to: sampleTrack)
    _ = try await (isPictureDone, isSoundDone)
    await writer.finishWriting()
    if let error = writer.error { throw error }
}

func pass(
    _ samples: sending AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>,
    to track: sending AVAssetWriterInput.SampleBufferReceiver
) async throws {
    while let sample = try await samples.next() { try await track.append(sample) }
    track.finish()
}

// MARK: RAW

/// The smallest DNG that counts as one: a pattern of single-color pixels, and what a decoder has to know about them.
func makeRAW(_ name: String, takenAt date: String, in folder: URL) throws {
    let width = 640, height = 480
    var pixels = Data(capacity: width * height * 2)
    for y in 0..<height {
        for x in 0..<width { pixels.append(littleEndian: UInt16((x * 64 + y * 32 + (x ^ y) % 7 * 512) % 60_000)) }
    }
    let exif: [Tag] = [.text(36867, date), .text(36881, "+00:00")]
    // From the light of day to the colors of the sensor. Any matrix that can be turned around will do.
    let colors: [UInt32] = [1, 1, 0, 1, 0, 1, 0, 1, 1, 1, 0, 1, 0, 1, 0, 1, 1, 1]
    var main: [Tag] = [
        .longs(254, [0]), .longs(256, [UInt32(width)]), .longs(257, [UInt32(height)]), .shorts(258, [16]),
        .shorts(259, [1]), .shorts(262, [32803]), .text(271, "Look Twice"), .text(272, "Fixture"), .longs(273, [0]),
        .shorts(274, [1]), .shorts(277, [1]), .longs(278, [UInt32(height)]), .longs(279, [UInt32(pixels.count)]),
        .shorts(284, [1]), .shorts(33421, [2, 2]), .bytes(33422, [0, 1, 1, 2]), .longs(34665, [0]),
        .bytes(50706, [1, 4, 0, 0]), .bytes(50707, [1, 1, 0, 0]), .text(50708, "Look Twice Fixture"),
        .longs(50717, [65_535]), Tag(50721, type: 10, count: 9, colors),
        Tag(50728, type: 5, count: 3, [1, 1, 1, 1, 1, 1]), .shorts(50778, [21]),
    ]
    // The file starts with 8 bytes that say what it is. The list of the picture follows, then the one with its date,
    // then the pixels.
    let exifStart = 8 + main.reduce(6) { $0 + $1.length }
    let pixelStart = exifStart + exif.reduce(6) { $0 + $1.length }
    main[main.firstIndex { $0.number == 273 }!] = .longs(273, [UInt32(pixelStart)])
    main[main.firstIndex { $0.number == 34665 }!] = .longs(34665, [UInt32(exifStart)])
    var file = Data([0x49, 0x49, 42, 0, 8, 0, 0, 0])
    file.append(main.list(at: 8))
    file.append(exif.list(at: exifStart))
    file.append(pixels)
    try file.write(to: folder.appending(component: name))
}

/// One entry of a TIFF list. A value of more than four bytes stands after the list.
struct Tag {
    let number: UInt16
    let type: UInt16
    let count: UInt32
    let value: Data

    init(_ number: UInt16, type: UInt16, count: Int, _ value: Data) {
        self.number = number
        self.type = type
        self.count = UInt32(count)
        // Every value starts at an even place.
        self.value = value.count % 2 == 0 ? value : value + [0]
    }

    init(_ number: UInt16, type: UInt16, count: Int, _ values: [UInt32]) {
        self.init(number, type: type, count: count, values.reduce(into: Data()) { $0.append(littleEndian: $1) })
    }

    static func bytes(_ number: UInt16, _ values: [UInt8]) -> Tag {
        Tag(number, type: 1, count: values.count, Data(values))
    }
    static func text(_ number: UInt16, _ text: String) -> Tag {
        Tag(number, type: 2, count: text.utf8.count + 1, Data(text.utf8) + [0])
    }
    static func shorts(_ number: UInt16, _ values: [UInt16]) -> Tag {
        Tag(number, type: 3, count: values.count, values.reduce(into: Data()) { $0.append(littleEndian: $1) })
    }
    static func longs(_ number: UInt16, _ values: [UInt32]) -> Tag { Tag(number, type: 4, count: values.count, values) }

    var length: Int { 12 + (value.count > 4 ? value.count : 0) }
}

extension [Tag] {
    /// The list as it stands in the file, with the long values right behind it.
    func list(at start: Int) -> Data {
        var list = Data(), values = Data()
        let valueStart = start + 6 + count * 12
        list.append(littleEndian: UInt16(count))
        for tag in self {
            list.append(littleEndian: tag.number)
            list.append(littleEndian: tag.type)
            list.append(littleEndian: tag.count)
            if tag.value.count > 4 {
                list.append(littleEndian: UInt32(valueStart + values.count))
                values.append(tag.value)
            } else {
                list.append(tag.value + Data(count: 4 - tag.value.count))
            }
        }
        list.append(littleEndian: UInt32(0))
        return list + values
    }
}

extension Data {
    mutating func append<Number: FixedWidthInteger>(littleEndian number: Number) {
        Swift.withUnsafeBytes(of: number.littleEndian) { append(contentsOf: $0) }
    }
}

// MARK: A large library

/// Ten photos every four hours, a few seconds apart. Each shows another part of a sample picture, so no two are equal.
func makeMany(_ count: Int, from pictures: [URL], in folder: URL) throws {
    let size: [CFString: Any] = [
        kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1000,
    ]
    let pictures = pictures.compactMap { url in
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap {
            CGImageSourceCreateThumbnailAtIndex($0, 0, size as CFDictionary)
        }
    }.filter { $0.width >= 900 && $0.height >= 700 }
    let clock = DateFormatter()
    clock.locale = Locale(identifier: "en_US_POSIX")
    clock.timeZone = .gmt
    clock.dateFormat = "yyyy:MM:dd HH:mm:ss"
    for number in 0..<count {
        let (scene, place) = number.quotientAndRemainder(dividingBy: 10)
        let (round, sample) = scene.quotientAndRemainder(dividingBy: pictures.count)
        let part = CGRect(x: place * 10, y: round % 100, width: 800, height: 600)
        let taken = Date(timeIntervalSince1970: 1_700_000_000 + Double(scene * 14_400 + place * 5))
        let exif = [
            kCGImagePropertyExifDateTimeOriginal: clock.string(from: taken),
            kCGImagePropertyExifOffsetTimeOriginal: "+00:00",
        ]
        let file = folder.appending(component: "fixture-many-\(number).jpg")
        guard let picture = pictures[sample].cropping(to: part),
            let target = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw Failure("\(file.lastPathComponent) cannot be written.") }
        // Small files, so that tens of thousands fit into a free iCloud account.
        let options =
            [kCGImagePropertyExifDictionary: exif, kCGImageDestinationLossyCompressionQuality: 0.5] as [CFString: Any]
        CGImageDestinationAddImage(target, picture, options as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw Failure("\(file.lastPathComponent) cannot be written.") }
    }
}

// MARK: Everything

let arguments = CommandLine.arguments, count = arguments.count == 4 ? Int(arguments[3]) : nil
guard arguments.count == 3 || count != nil else {
    print("swift Tests/Fixtures/MakeFixtures.swift SampleLibrary FOLDER [COUNT]")
    exit(2)
}
let samples = URL(filePath: arguments[1], directoryHint: .isDirectory)
let folder = URL(filePath: arguments[2], directoryHint: .isDirectory)
do {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    // What an earlier run made would be in the way. Whatever else is in there is somebody's own.
    let earlier = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0 != ".DS_Store" }
    if let other = earlier.first(where: { !$0.hasPrefix("fixture-") }) {
        throw Failure("\(folder.path) holds \(other), which is no fixture. Name a folder that is empty or not there yet.")
    }
    for name in earlier { try FileManager.default.removeItem(at: folder.appending(component: name)) }
    let list = try Data(contentsOf: samples.appending(component: "sample-library.json"))
    let items = try JSONDecoder().decode(Samples.self, from: list).items
    if let count {
        let photos = items.filter { $0.kind == nil }.map { samples.appending(component: $0.file) }
        try makeMany(count, from: photos, in: folder)
        exit(0)
    }
    for item in items {
        let source = samples.appending(component: item.file)
        if item.kind == "video" || item.kind == "screenRecording" {
            try await makeVideo(item, from: source, in: folder)
        } else {
            try makePicture(item, from: source, in: folder)
        }
        if let motion = item.motion {
            try FileManager.default.copyItem(
                at: samples.appending(component: motion), to: folder.appending(component: item.stem + ".mov"))
        }
        // The other half of a RAW and JPEG pair.
        if item.kind == "raw", let date = item.exifDate { try makeRAW(item.stem + ".dng", takenAt: date, in: folder) }
    }
    try makeRAW("fixture-raw.dng", takenAt: "2026:03:22 09:20:00", in: folder)
    let camera = Samples.Item(
        file: "camera.mov", kind: "video", taken: "2026-07-16T12:00:00", place: [43.7034, -7.4693])
    try await makeCameraVideo(camera, from: samples.appending(component: "waves.mov"), in: folder)
} catch {
    print("The fixtures are not complete: \(error)")
    exit(1)
}
for name in try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() {
    let size = try FileManager.default.attributesOfItem(atPath: folder.appending(component: name).path)[.size]
    print("\(name) \(size ?? "")")
}
