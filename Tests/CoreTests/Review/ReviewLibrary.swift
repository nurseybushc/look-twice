import Foundation
import LookTwiceCore

/// What the review functions are handed, made by hand or at random.
struct ReviewLibrary {
    var rows: [ItemID: AssetRow] = [:]
    var queue = QueueState()
    var progress: [YearMonth: MonthProgress] = [:]
    var calendar: Calendar

    init(_ calendar: Calendar = .inZone("America/New_York")) {
        self.calendar = calendar
        queue.locks.allowsRAW = true
        queue.locks.allowsBursts = true
    }

    /// Adds a photo, or whatever `change` makes of it.
    mutating func add(
        _ id: ItemID, at date: Date? = nil, size: ItemSize = .known(1), _ change: (inout LibraryItem) -> Void = { _ in }
    ) {
        var item = LibraryItem(id: id, capturedAt: date, modifiedAt: date, pixelWidth: 4032, pixelHeight: 3024)
        change(&item)
        rows[id] = AssetRow(item, size: size)
    }

    mutating func decide(_ id: ItemID, stale: StaleReason? = nil) {
        queue.decisions[id] = Decision(
            item: id, state: rows[id]!.state, source: .months, decidedAt: Date(), stale: stale)
    }
}

extension Calendar {
    static func inZone(_ zone: String, _ identifier: Identifier = .gregorian) -> Calendar {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    /// A time on the clocks of this calendar's time zone.
    func time(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }
}

extension ItemSize {
    static func known(_ bytes: Int64) -> ItemSize { ItemSize(bytes: bytes, source: .exact) }
    static func estimated(_ bytes: Int64) -> ItemSize { ItemSize(bytes: bytes, source: .estimate) }
}

// MARK: - At random

extension ReviewLibrary {
    /// The same seed gives the same numbers on every run.
    struct Random: RandomNumberGenerator {
        var state: UInt64
        init(seed: UInt64) { state = seed }

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }

        mutating func chance(_ share: Double) -> Bool { Double.random(in: 0..<1, using: &self) < share }
        mutating func pick<Element>(_ items: [Element]) -> Element { items.randomElement(using: &self)! }
    }

    /// Until 2011 the clocks of St. John's went back over midnight.
    private static let zones = [
        "America/New_York", "Europe/London", "Asia/Tokyo", "America/Sao_Paulo", "Asia/Kathmandu", "Pacific/Apia",
        "America/St_Johns",
    ]

    /// A small library with what tends to go wrong in it: equal sizes, shared and missing dates, dates around a
    /// clock change and the end of a month, and every kind of lock and stale decision.
    static func random(_ random: inout Random) -> ReviewLibrary {
        let calendars: [Calendar.Identifier] = [.gregorian, .gregorian, .buddhist, .japanese, .hebrew, .chinese]
        var library = ReviewLibrary(.inZone(random.pick(zones), random.pick(calendars)))
        library.queue.locks.allowsRAW = random.chance(0.5)
        library.queue.locks.allowsBursts = random.chance(0.5)

        let center = Date(timeIntervalSince1970: Double.random(in: 1.0e9...1.8e9, using: &random))
        let edges = [
            library.calendar.timeZone.nextDaylightSavingTimeTransition(after: center) ?? center,
            library.calendar.dateInterval(of: .month, for: center)!.end,
            library.calendar.dateInterval(of: .day, for: center)!.end,
        ]
        for number in 0..<Int.random(in: 0...60, using: &random) {
            let id = ItemID("\(number)")
            let spread = random.pick([60.0, 7_200, 200_000, 8_000_000])
            let date = random.pick(edges) + Double.random(in: -spread...spread, using: &random).rounded()
            let size = ItemSize(
                bytes: random.pick([0, 1, 5, 5, 5, 90]), source: random.pick([.exact, .measured, .tracks, .estimate]))
            library.add(id, at: random.chance(0.1) ? nil : date, size: size) { item in
                switch Int.random(in: 0..<6, using: &random) {
                case 0: item.media = .video
                case 1: (item.media, item.traits) = (.video, .screenRecording)
                case 2: item.traits = .screenshot
                case 3: item.traits = [.live, .hdr]
                default: break
                }
                item.isFavorite = random.chance(0.1)
                if random.chance(0.1) { item.burst = "burst" }
                if random.chance(0.1) {
                    item.files = [LibraryFile(role: .photo, name: "a.DNG", type: "com.adobe.raw-image", isRAW: true)]
                }
            }
            library.rows[id]!.isUtility = random.pick([nil, true, false])
            if library.rows[id]!.analysis == .pending, random.chance(0.6) {
                library.rows[id]!.analysis = random.pick(
                    [.analyzed, .analyzed, .skipped(.noLocalPreview), .skipped(.copyOfItemInView), .skipped(.failed)])
            }
            if random.chance(0.4) { library.decide(id, stale: random.pick([nil, nil, .edited, .keeperQueued])) }
            if random.chance(0.05) { library.queue.locks.unresolved.insert(id) }
            if random.chance(0.05) { library.queue.locks.otherHalves.insert(id) }
            if random.chance(0.05) { library.queue.locks.copying = id }
            if random.chance(0.3) {
                // Sometimes it was passed while its date still put it in another month.
                let month = YearMonth(random.chance(0.8) ? date : center, calendar: library.calendar)
                library.progress[month, default: MonthProgress()].reviewed.append(id)
            }
        }
        // The queue can be a moment ahead of the index.
        library.queue.decisions["gone"] = Decision(
            item: "gone", state: ItemState(modifiedAt: nil), source: .videos, decidedAt: center)
        return library
    }

    /// The lock rules once more, spelled out.
    func isLocked(_ row: AssetRow) -> Bool {
        let locks = queue.locks
        return row.state.isRAW && !locks.allowsRAW || row.burst != nil && !locks.allowsBursts
            || locks.unresolved.contains(row.id) || locks.otherHalves.contains(row.id) || locks.copying == row.id
    }

    /// The items with a date by the day or month they were taken in, newest first and each in capture order. It
    /// shares nothing with how Core finds them.
    func dated(by unit: Calendar.Component) -> [[AssetRow]] {
        var parts: [[Int]: [AssetRow]] = [:]
        for row in rows.values {
            guard let date = row.capturedAt else { continue }
            let part = calendar.dateComponents([.era, .year, .month, .isLeapMonth, .day], from: date)
            var name = [part.era!, part.year!, part.month!, part.isLeapMonth == true ? 1 : 0]
            if unit == .day { name.append(part.day!) }
            parts[name, default: []].append(row)
        }
        return parts.sorted { $1.key.lexicographicallyPrecedes($0.key) }
            .map { $0.value.sorted { ($0.capturedAt!, $0.id) < ($1.capturedAt!, $1.id) } }
    }
}
