import Foundation
import LookTwiceCore

/// One line of input: a library with its settings, what happens to it, and the rules that are switched off.
public struct Script: Sendable {
    public var scenario: Scenario
    /// A verb and its arguments each.
    public var events: [[JSON]]
    public var off: Set<ContractRule>

    public init(text: String) throws(Malformed) { try self.init(JSON(text: text)) }

    public init(_ line: JSON) throws(Malformed) {
        var fields = try Fields(line)
        scenario = try Scenario(fields.take("scenario") ?? .object([:]))
        events = try fields.take("events")?.array().map { event throws(Malformed) in try event.array() } ?? []
        let rules = Dictionary(uniqueKeysWithValues: ContractRule.allCases.map { ($0.rawValue, $0) })
        off = Set(try fields.take("off")?.array().map { rule throws(Malformed) in try rule.word(of: rules) } ?? [])
        try fields.finish()
    }
}

/// The library and the settings a run starts from.
public struct Scenario: Sendable {
    public var access = PhotosAccess.full
    public var level = GroupingLevel.standard
    public var sharesLibrary = false
    public var gates = Gates()
    public var items: [Item] = []

    static let access: [String: PhotosAccess] = ["full": .full, "limited": .limited, "none": .declined]
    static let levels = Dictionary(uniqueKeysWithValues: GroupingLevel.allCases.map { ($0.rawValue, $0) })

    init(_ scenario: JSON) throws(Malformed) {
        var fields = try Fields(scenario)
        access = try fields.take("access")?.word(of: Self.access) ?? .full
        level = try fields.take("level")?.word(of: Self.levels) ?? .standard
        sharesLibrary = try fields.take("shares")?.bool() ?? false
        gates = try Self.gates(fields.take("gates") ?? .object([:]))
        items = try fields.take("items")?.array().map { item throws(Malformed) in try Item(item) } ?? []
        try fields.finish()
        guard Set(items.map(\.id)).count == items.count else { throw Malformed("two items have the same id") }
    }

    private static func gates(_ json: JSON) throws(Malformed) -> Gates {
        var fields = try Fields(json)
        var gates = Gates()
        gates.realDeletes = true
        gates.rawQueueing = try fields.take("raw")?.bool() ?? true
        gates.burstQueueing = try fields.take("burst")?.bool() ?? true
        gates.copyJobs = try fields.take("copies")?.bool() ?? true
        gates.levels = [.strict: 0.1, .standard: 0.2, .relaxed: 0.3]
        if let thresholds = try fields.take("levels")?.object() {
            gates.levels = [:]
            for (level, threshold) in thresholds {
                gates.levels[try JSON.string(level).word(of: levels)] = try threshold.number()
            }
        }
        let faceBand = try fields.take("face_band") ?? .number(0.1)
        gates.faceBandWidth = faceBand == .null ? nil : try faceBand.number()
        try fields.finish()
        return gates
    }
}

/// An item as the script describes it.
public struct Item: Sendable {
    enum Kind: String, CaseIterable { case photo, live, video, screenshot, raw }

    public let id: ItemID
    let kind: Kind
    let name: String
    let time: Double
    /// nil is far from every other photo.
    let look: Double?
    let scores: ImageScores
    let isFavorite, isEdited, isPick, isHidden, isSelected: Bool
    let burst: String?

    init(_ item: JSON) throws(Malformed) {
        var fields = try Fields(item)
        guard let id = try fields.take("id")?.string() else { throw Malformed("an item has no id") }
        guard !id.isEmpty, !id.hasPrefix("copy-") else { throw Malformed("an item cannot be called \"\(id)\"") }
        self.id = ItemID(id)
        let kinds = Dictionary(uniqueKeysWithValues: Kind.allCases.map { ($0.rawValue, $0) })
        kind = try fields.take("kind")?.word(of: kinds) ?? .photo
        name = try fields.take("name")?.string() ?? "\(id).\(kind.fileExtension)"
        time = try fields.take("time")?.number() ?? 0
        look = try fields.take("look")?.number()
        scores = ImageScores(
            aesthetics: try fields.take("aesthetics")?.number() ?? 0,
            faces: try fields.take("faces")?.array().map { face throws(Malformed) in try face.number() } ?? [])
        isFavorite = try fields.take("favorite")?.bool() ?? false
        isEdited = try fields.take("edited")?.bool() ?? false
        isPick = try fields.take("pick")?.bool() ?? false
        isHidden = try fields.take("hidden")?.bool() ?? false
        isSelected = try fields.take("selected")?.bool() ?? true
        let burst = try fields.take("burst") ?? .null
        self.burst = burst == .null ? nil : try burst.string()
        try fields.finish()
    }

    static func date(atSecond second: Double) -> Date { Date(timeIntervalSinceReferenceDate: 750_000_000 + second) }

    /// The item as Photos has it.
    var inLibrary: LibraryItem {
        let isVideo = kind == .video
        var files = [LibraryFile(role: isVideo ? .video : .photo, name: name, type: kind.fileType, isRAW: kind == .raw)]
        if kind == .live { files.append(LibraryFile(role: .pairedVideo, name: nil, type: Kind.video.fileType)) }
        let (width, height) = kind.pixels
        return LibraryItem(
            id: id, media: isVideo ? .video : .photo,
            traits: kind == .live ? .live : kind == .screenshot ? .screenshot : [],
            capturedAt: Self.date(atSecond: time), pixelWidth: width, pixelHeight: height, duration: isVideo ? 10 : 0,
            isFavorite: isFavorite, isEdited: isEdited, burst: burst, isBurstPick: isPick, files: files)
    }
}

extension Item.Kind {
    var fileExtension: String {
        switch self {
        case .photo, .live: "HEIC"
        case .video: "MOV"
        case .screenshot: "PNG"
        case .raw: "DNG"
        }
    }

    var fileType: String {
        switch self {
        case .photo, .live: "public.heic"
        case .video: "com.apple.quicktime-movie"
        case .screenshot: "public.png"
        case .raw: "com.adobe.raw-image"
        }
    }

    var pixels: (width: Int, height: Int) {
        switch self {
        case .photo, .live, .raw: (4032, 3024)
        case .video: (3840, 2160)
        case .screenshot: (1206, 2622)
        }
    }
}

/// The fields of an object, taken one by one, so that one the protocol does not know is noticed.
private struct Fields {
    private var rest: [String: JSON]

    init(_ json: JSON) throws(Malformed) { rest = try json.object() }

    mutating func take(_ name: String) throws(Malformed) -> JSON? { rest.removeValue(forKey: name) }

    func finish() throws(Malformed) {
        if let name = rest.keys.min() { throw Malformed("there is no field \"\(name)\" here") }
    }
}

/// The arguments of an event, read from left to right.
struct Arguments {
    private var rest: ArraySlice<JSON>

    init(_ event: [JSON]) { rest = event[...] }

    var isEmpty: Bool { rest.isEmpty }

    mutating func next() throws(Malformed) -> JSON {
        guard let first = rest.popFirst() else { throw Malformed("the event is cut short") }
        return first
    }
    mutating func id() throws(Malformed) -> ItemID { ItemID(try next().string()) }

    /// Whether this word comes next. If it does, it is taken.
    mutating func has(_ word: String) -> Bool {
        guard rest.first == .string(word) else { return false }
        rest.removeFirst()
        return true
    }

    func finish() throws(Malformed) {
        if let first = rest.first { throw Malformed("\(first) is one argument too many") }
    }
}
