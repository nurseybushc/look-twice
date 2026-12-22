import Foundation
import LookTwiceCore

// What goes to a test device and what comes back. `Tests/Evaluation/evaluate` compiles this file as well, through a
// link, so the device and the judging cannot differ in how they read a table or a measurement.

/// A table as Numbers or a text editor saves it. Its first line names the columns.
///
/// Numbers separates cells with commas or with semicolons, by region, and puts a cell that holds one in quotes.
struct CSVTable {
    private(set) var columns: [String] = []
    /// The rows that hold anything, each with its line in the file.
    private(set) var rows: [(line: Int, cells: [String: String])] = []

    init(_ text: String) {
        var separator: Character = ","
        // Some programs begin a file with a mark that nobody sees.
        let lines = text.drop { $0 == "\u{FEFF}" }.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        for (place, line) in lines.enumerated() {
            if columns.isEmpty, line.contains(";") { separator = ";" }
            var cells = [""]
            var isQuoted = false
            for character in line {
                if character == "\"" {
                    isQuoted.toggle()
                } else if character == separator, !isQuoted {
                    cells.append("")
                } else {
                    cells[cells.count - 1].append(character)
                }
            }
            cells = cells.map { $0.trimmingCharacters(in: .whitespaces) }
            if columns.isEmpty {
                columns = cells.map { $0.lowercased() }
            } else if cells.contains(where: { !$0.isEmpty }) {
                rows.append((place + 1, Dictionary(zip(columns, cells)) { first, _ in first }))
            }
        }
    }
}

/// What a test device saw in one set of photos: all that grouping and ranking go by, and no picture.
struct MeasuredSet: Codable {
    struct Photo: Codable {
        let file: String
        let capturedAt: Date?
        let width: Int
        let height: Int
        let isFavorite: Bool
        let isEdited: Bool
        let isRAW: Bool
        let burst: String?
        let isBurstPick: Bool
        /// Why the app leaves it out of the comparison.
        var skip: AnalysisSkip?
        /// nil when Vision could not score it, and so are the next two.
        var aesthetics: Double?
        var isUtility: Bool?
        var faces: [Double]?
        /// How far it is from each later photo it was compared with, by file name.
        var distances: [String: Double] = [:]
    }

    let device: String
    let iOS: String
    /// Of the feature prints.
    let revision: Int
    /// How many of the photos after it each one was compared with, and up to how many seconds later.
    let neighborLimit: Int
    let neighborWindow: TimeInterval
    /// In the order they were taken.
    private(set) var photos: [Photo] = []
}

extension MeasuredSet {
    /// Looks at photos the way the app's scan does, but compares each with three times as many others, up to three
    /// times as far away. Both limits are chosen from what comes out, so it has to show what more would bring.
    init(of items: [LibraryItem], with analyzer: some ImageAnalyzer, device: String, iOS: String) async {
        self.device = device
        self.iOS = iOS
        revision = analyzer.featurePrintRevision
        neighborLimit = 3 * StartingValues.neighborLimit
        neighborWindow = 3 * StartingValues.neighborWindow

        // A photo that cannot be read is nobody's neighbor, as in the app.
        var read: [(place: Int, print: any FeaturePrint)] = []
        for (item, var photo) in items.map({ ($0, Photo($0)) }).sorted(by: { $0.1.isBefore($1.1) }) {
            if case .skipped(let skip) = AssetRow(item, size: ItemSize(bytes: 0, source: .estimate)).analysis {
                photo.skip = skip
            } else {
                do throws(AnalysisSkip) {
                    let print = try await analyzer.featurePrint(of: item.id)
                    for (place, earlier) in read.suffix(neighborLimit)
                    where photo.seconds(after: photos[place]) <= neighborWindow {
                        // The app never groups two photos that cannot be compared.
                        photos[place].distances[photo.file] =
                            (try? earlier.distance(to: print)) ?? .greatestFiniteMagnitude
                    }
                    read.append((photos.count, print))
                    if let scores = try? await analyzer.scores(of: item.id) {
                        photo.aesthetics = scores.aesthetics
                        photo.isUtility = scores.isUtility
                        photo.faces = scores.faces
                    }
                } catch {
                    photo.skip = error
                }
            }
            photos.append(photo)
        }
    }
}

extension MeasuredSet.Photo {
    fileprivate init(_ item: LibraryItem) {
        file = item.fileName ?? ""
        capturedAt = item.capturedAt
        width = item.pixelWidth
        height = item.pixelHeight
        isFavorite = item.isFavorite
        isEdited = item.isEdited
        isRAW = item.isRAW
        burst = item.burst
        isBurstPick = item.isBurstPick
    }

    /// Of two photos taken at the same moment, the app puts the smaller identifier first. Here that is the file name.
    func isBefore(_ other: Self) -> Bool {
        (capturedAt ?? .distantFuture, file) < (other.capturedAt ?? .distantFuture, other.file)
    }

    func seconds(after earlier: Self) -> TimeInterval {
        (capturedAt ?? .distantFuture).timeIntervalSince(earlier.capturedAt ?? .distantPast)
    }
}

#if os(iOS)
import LookTwicePhotos
import Testing

/// Looks at one set of labeled photos in the library of a test device and attaches what it finds. It changes nothing.
/// `Evaluation/README.md` tells a person how to run it.
@Suite struct MeasurePhotoSet {
    private static let labels = #bundle.url(forResource: "labels", withExtension: "csv")

    @Test(.enabled(if: labels != nil, "Copy the labels.csv of a set into Tests/DeviceTests to measure that set."))
    func everyLabeledPhotoIsMeasured() async throws {
        try #require(!ProcessInfo.processInfo.isiOSAppOnMac, "A Mac's photo library is a real one.")
        try #require(await PhotosAccess.request() == .full, "Allow full access to Photos and run this again.")

        let table = CSVTable(try String(contentsOf: #require(Self.labels), encoding: .utf8))
        let names = Set(table.rows.compactMap { $0.cells["file"] })
        try #require(!names.isEmpty, "labels.csv names no photo.")
        let library = PhotoKitLibrary()
        let photos = library.items(Set(library.identifiers())).values.filter { $0.media == .photo }
        let found = Dictionary(grouping: photos) { $0.fileName ?? "" }.filter { names.contains($0.key) }
        for name in names.sorted() where found[name]?.count != 1 {
            Issue.record("\(name) is in this library \(found[name]?.count ?? 0) times.")
        }
        guard found.count == names.count, found.values.allSatisfy({ $0.count == 1 }) else { return }

        var system = utsname()
        uname(&system)
        let device = withUnsafeBytes(of: system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        let iOS = ProcessInfo.processInfo.operatingSystemVersion
        let measured = await MeasuredSet(
            of: found.values.flatMap(\.self), with: VisionAnalyzer(), device: device,
            iOS: "\(iOS.majorVersion).\(iOS.minorVersion).\(iOS.patchVersion)")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        Attachment.record(try encoder.encode(measured), named: "measurement.json")
    }
}
#endif
