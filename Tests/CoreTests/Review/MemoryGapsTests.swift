import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

@Suite struct MemoryGapsTests {
    var library = ReviewLibrary()

    private func gaps(_ removed: ItemID...) -> [Gap] { library.gaps(removing: removed) }

    @Test mutating func aDayIsNamedOnceTheListHoldsAllOfIt() {
        let calendar = library.calendar
        library.add("morning", at: calendar.time(2026, 5, 2, 9))
        library.add("evening", at: calendar.time(2026, 5, 2, 21)) { $0.media = .video }
        library.add("other day", at: calendar.time(2026, 5, 3))
        #expect(gaps("morning") == [])
        #expect(gaps("evening", "morning") == [Gap(.day, calendar.time(2026, 5, 2, 0), "morning", "evening")])
        #expect(gaps() == [])
    }

    @Test mutating func theDaysOfANamedMonthAreLeftOut() {
        let calendar = library.calendar
        library.add("a", at: calendar.time(2026, 5, 2))
        library.add("b", at: calendar.time(2026, 5, 3))
        library.add("c", at: calendar.time(2026, 6, 1))
        library.add("d", at: calendar.time(2026, 6, 2))
        #expect(
            gaps("a", "b", "c") == [
                Gap(.month, calendar.time(2026, 5, 1, 0), "a", "b"), Gap(.day, calendar.time(2026, 6, 1, 0), "c"),
            ])
    }

    @Test mutating func screenshotsRecordingsAndUndatedItemsMakeNoDifference() {
        let calendar = library.calendar
        library.add("photo", at: calendar.time(2026, 5, 2))
        library.add("recording", at: calendar.time(2026, 5, 2)) { ($0.media, $0.traits) = (.video, .screenRecording) }
        library.add("screenshot", at: calendar.time(2026, 5, 3)) { $0.traits = .screenshot }
        library.add("kept", at: calendar.time(2026, 5, 4))
        library.add("undated")
        // May 3 never had a photo, so it has nothing to lose.
        #expect(gaps("screenshot", "recording", "undated") == [])
        #expect(gaps("photo") == [Gap(.day, calendar.time(2026, 5, 2, 0), "photo")])
        #expect(gaps("photo", "recording") == [Gap(.day, calendar.time(2026, 5, 2, 0), "photo")])
        // A month that keeps nothing but a screenshot and a screen recording is empty.
        #expect(gaps("photo", "kept") == [Gap(.month, calendar.time(2026, 5, 1, 0), "photo", "kept")])
    }

    @Test mutating func midnightDividesTwoDaysToTheMinute() {
        let calendar = library.calendar
        library.add("late", at: calendar.time(2026, 5, 31, 23, 59))
        library.add("early", at: calendar.time(2026, 6, 1, 0, 1))
        library.add("june", at: calendar.time(2026, 6, 2, 23, 59))
        library.add("next", at: calendar.time(2026, 6, 3, 0, 1))
        library.add("may", at: calendar.time(2026, 5, 1))
        #expect(gaps("late") == [Gap(.day, calendar.time(2026, 5, 31, 0), "late")])
        #expect(gaps("early") == [Gap(.day, calendar.time(2026, 6, 1, 0), "early")])
        #expect(
            gaps("early", "june") == [
                Gap(.day, calendar.time(2026, 6, 2, 0), "june"), Gap(.day, calendar.time(2026, 6, 1, 0), "early"),
            ])
        #expect(gaps("early", "june", "next") == [Gap(.month, calendar.time(2026, 6, 1, 0), "early", "june", "next")])
    }

    /// The day the clocks change has 23 or 25 hours, and its last minute still belongs to it.
    @Test(arguments: [(3, 8, 23), (11, 1, 25)])
    func theDayTheClocksChangeIsOneDay(month: Int, day: Int, hours: Int) {
        var library = library
        let start = library.calendar.time(2026, month, day, 0)
        let end = start + Double(hours) * 3600
        library.add("before", at: start - 60)
        library.add("first", at: start + 60)
        library.add("last", at: end - 60)
        library.add("after", at: end + 60)
        library.add("kept", at: library.calendar.time(2026, month, 20))
        #expect(library.gaps(removing: ["first"]) == [])
        #expect(library.gaps(removing: ["last"]) == [])
        #expect(library.gaps(removing: ["first", "last"]) == [Gap(.day, start, "first", "last")])
        #expect(library.gaps(removing: ["after"]) == [Gap(.day, end, "after")])
    }

    /// In 2010 the clocks of St. John's went back at 0:01 on November 7, to 23:01 the day before.
    @Test func anHourThatComesBackAfterMidnightBelongsToTheOldDay() throws {
        var library = ReviewLibrary(.inZone("America/St_Johns"))
        let zone = library.calendar.timeZone
        let change = try #require(zone.nextDaylightSavingTimeTransition(after: library.calendar.time(2010, 10, 1)))
        library.add("sixth", at: change - 600)
        library.add("seventh", at: change - 30)
        library.add("sixth again", at: change + 600)
        library.add("seventh again", at: change + 7200)
        library.add("kept", at: library.calendar.time(2010, 11, 20))
        #expect(library.gaps(removing: ["sixth", "seventh"]) == [])
        #expect(
            library.gaps(removing: ["sixth", "sixth again"])
                == [Gap(.day, library.calendar.time(2010, 11, 6, 0), "sixth", "sixth again")])
    }

    @Test mutating func theTimeZoneOfTheCalendarDecidesTheDay() {
        library.add("a", at: library.calendar.time(2026, 5, 2, 20))
        library.add("b", at: library.calendar.time(2026, 5, 2, 23))
        library.add("kept", at: library.calendar.time(2026, 5, 20))
        #expect(gaps("a") == [])
        // Two hours further east, midnight falls between the two.
        library.calendar = .inZone("America/Noronha")
        #expect(gaps("a") == [Gap(.day, library.calendar.time(2026, 5, 2, 0), "a")])
    }

    @Test mutating func monthsComeFirstAndTheNewestLeadsEachPart() {
        let calendar = library.calendar
        for month in 1...3 { library.add(ItemID("\(month)"), at: calendar.time(2026, month, 2)) }
        for day in 2...4 { library.add(ItemID("7.\(day)"), at: calendar.time(2026, 7, day)) }
        let removed = Array(library.rows.keys)
        library.add("kept", at: calendar.time(2026, 7, 9))
        let all = MemoryGaps(removing: removed, rows: library.rows, calendar: calendar)
        #expect(all.entries.map(\.items) == [["3"], ["2"], ["1"], ["7.4"], ["7.3"], ["7.2"]])
        #expect(Set(all.entries.map(\.id)).count == 6)
        // The notice names the first few and counts the rest.
        #expect(all.named.count == StartingValues.memoryGapsShown)
        #expect(all.unnamed == 6 - StartingValues.memoryGapsShown)
        let one = MemoryGaps(removing: ["3"], rows: library.rows, calendar: calendar)
        #expect((one.named.count, one.unnamed) == (1, 0))
    }

    @Test func aCopyKeepsTheDayOfItsOriginal() async throws {
        let day = 86_400.0
        let stage = try await ReviewStage(.video("v"), .video("w", at: 2 * day), .photo("kept", at: 4 * day))
        let copy = try await stage.copy("v")
        try await stage.engine.queue.deleteOriginal(replacedBy: copy)
        try await stage.engine.queue.delete("w", from: .videos)
        let list = try await stage.open("v", "w")
        #expect(stage.gaps(list).map(\.items) == [["w"]])
    }

    /// The app cannot see the photo outside the selection, so as far as it knows the day is empty.
    @Test func atLimitedAccessOnlyTheSelectionCounts() async throws {
        let stage = try await ReviewStage(.photo("a"), .photo("b", at: 100), .photo("kept", at: 200_000))
        try await stage.engine.queue.delete("a", from: .months)
        var list = try await stage.open("a")
        #expect(stage.gaps(list) == [])
        stage.library.setSelected(false, "b")
        stage.library.setAccess(.limited)
        await stage.deliver()
        list = try await stage.open("a")
        #expect(stage.gaps(list).map(\.items) == [["a"]])
    }

    /// The list does not hold the photo that is hidden, so it can still be confirmed.
    @Test func hidingTheOtherPhotoOfADayNamesTheDayAndLeavesTheListAlone() async throws {
        let stage = try await ReviewStage(.photo("a"), .photo("b", at: 100), .photo("kept", at: 200_000))
        try await stage.engine.queue.delete("a", from: .months)
        let list = try await stage.open("a")
        #expect(stage.gaps(list) == [])
        stage.library.setHidden(true, "b")
        await stage.deliver()
        #expect(stage.gaps(list).map(\.items) == [["a"]])
        #expect(stage.queue.openReview == list.id)
        guard case .answered(let summary, _) = await stage.engine.queue.confirm(list.id) else {
            Issue.record("The list was not sent.")
            return
        }
        #expect(summary.removed == 1)
        #expect(stage.library.requests == [["a"]])
    }

    @Test func randomLibrariesMatchANaiveSearch() {
        var random = ReviewLibrary.Random(seed: 4)
        for _ in 0..<400 {
            var library = ReviewLibrary.random(&random)
            let share = random.pick([0.3, 0.8, 0.95])
            let removed = Set(library.rows.keys.sorted().filter { _ in random.chance(share) })
            // What does not count could just as well not be there.
            library.rows = library.rows.filter { _, row in row.traits.isEmpty || row.traits.contains(.live) }
            let emptied = { (rows: [AssetRow]) in rows.allSatisfy { removed.contains($0.id) } }
            let months = library.dated(by: .month).filter(emptied)
            let days = library.dated(by: .day).filter { day in
                emptied(day) && !months.contains { $0.contains(day[0]) }
            }
            let gaps = MemoryGaps(removing: Array(removed), rows: library.rows, calendar: library.calendar)
            #expect(gaps.entries.map(\.items) == (months + days).map { $0.map(\.id) })
            #expect(gaps.entries.filter { $0.span == .month }.count == months.count)
        }
    }
}

/// An entry as a test writes it down.
private struct Gap: Equatable {
    let span: MemoryGaps.Entry.Span
    let start: Date
    let items: [ItemID]

    init(_ span: MemoryGaps.Entry.Span, _ start: Date, _ items: ItemID...) {
        (self.span, self.start, self.items) = (span, start, items)
    }

    init(_ entry: MemoryGaps.Entry) { (span, start, items) = (entry.span, entry.start, entry.items) }
}

extension ReviewLibrary {
    fileprivate func gaps(removing items: [ItemID]) -> [Gap] {
        MemoryGaps(removing: items, rows: rows, calendar: calendar).entries.map(Gap.init)
    }
}

extension ReviewStage {
    fileprivate func gaps(_ list: Snapshot) -> [Gap] {
        MemoryGaps(removing: list.items, rows: rows, calendar: .inZone("GMT")).entries.map(Gap.init)
    }
}
