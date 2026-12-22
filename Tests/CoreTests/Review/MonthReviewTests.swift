import Bench
import Foundation
import LookTwiceCore
import LookTwiceFake
import Testing

@Suite struct MonthReviewTests {
    var library = ReviewLibrary()
    private var review: MonthReview { MonthReview(library) }

    @Test mutating func theNewestMonthComesFirstWithItsItemsInCaptureOrder() {
        let calendar = library.calendar
        library.add("b", at: calendar.time(2026, 3, 9))
        library.add("a", at: calendar.time(2026, 3, 9))
        library.add("first", at: calendar.time(2026, 3, 1))
        library.add("old", at: calendar.time(2025, 12, 24))
        #expect(review.months.map(\.month) == [YearMonth(year: 2026, month: 3), YearMonth(year: 2025, month: 12)])
        #expect(review.months.map(\.start) == [calendar.time(2026, 3, 1, 0), calendar.time(2025, 12, 1, 0)])
        #expect(review.months.map(\.left) == [["first", "a", "b"], ["old"]])
    }

    /// London starts and ends its summer time inside these months, and Auckland is most of a day ahead.
    @Test(arguments: ["America/New_York", "Europe/London", "Pacific/Auckland", "Asia/Kathmandu"], 1...12)
    func aMonthEndsAtMidnightOnTheClocksOfItsTimeZone(zone: String, month: Int) {
        var library = ReviewLibrary(.inZone(zone))
        library.add("before", at: library.calendar.time(2026, month, 1, 0, 0) - 60)
        library.add("at", at: library.calendar.time(2026, month, 1, 0, 0))
        library.add("after", at: library.calendar.time(2026, month, 1, 0, 1))
        #expect(MonthReview(library).months.map(\.left) == [["at", "after"], ["before"]])
    }

    /// In 2009 the clocks of St. John's went back at 0:01 on November 1, to 23:01 on October 31.
    @Test func anHourThatComesBackAfterMidnightBelongsToTheOldMonth() throws {
        var library = ReviewLibrary(.inZone("America/St_Johns"))
        let zone = library.calendar.timeZone
        let change = try #require(zone.nextDaylightSavingTimeTransition(after: library.calendar.time(2009, 10, 1)))
        library.add("october", at: change - 600)
        library.add("november", at: change - 30)
        library.add("october again", at: change + 600)
        library.add("november again", at: change + 7200)
        let months = MonthReview(library).months
        #expect(months.map(\.month.month) == [11, 10])
        #expect(months.map(\.left) == [["november", "november again"], ["october", "october again"]])
    }

    /// The years of the Japanese calendar start over with each emperor: 1996 and 2026 are both a year 8.
    @Test func monthsOfTwoErasStayApart() {
        var library = ReviewLibrary(.inZone("Asia/Tokyo", .japanese))
        let gregorian = Calendar.inZone("Asia/Tokyo")
        library.add("heisei", at: gregorian.time(1996, 12, 5))
        library.add("reiwa", at: gregorian.time(2026, 12, 5))
        library.add("later heisei", at: gregorian.time(2018, 12, 5))
        let months = MonthReview(library).months
        #expect(months.map(\.left) == [["reiwa"], ["later heisei"], ["heisei"]])
        #expect(Set(months.map(\.id)).count == 3)
    }

    @Test mutating func anItemIsDoneOnceItWasPassedOrHoldsADecisionThatStands() {
        let month = YearMonth(year: 2026, month: 3)
        for (day, id) in (["left", "passed", "queued", "stale", "both"] as [ItemID]).enumerated() {
            library.add(id, at: library.calendar.time(2026, 3, 1 + day))
        }
        library.progress[month] = MonthProgress(reviewed: ["passed", "both", "gone"])
        // Passed while it still had another date. This month has not shown it.
        library.progress[YearMonth(year: 2020, month: 1)] = MonthProgress(reviewed: ["left"])
        library.decide("queued")
        library.decide("both")
        library.decide("stale", stale: .keeperEdited)
        #expect(review.months.map(\.left) == [["left", "stale"]])
        #expect(review.months.map(\.reviewed) == [3])
    }

    @Test mutating func itemsThatCannotBeQueuedAreOnlyCounted() {
        library.queue.locks.allowsRAW = false
        library.queue.locks.allowsBursts = false
        library.queue.locks.copying = "copying"
        library.queue.locks.otherHalves = ["other half", "passed"]
        let day = library.calendar.time(2026, 3, 1)
        library.add("raw", at: day) { $0.files = [LibraryFile(role: .photo, name: nil, type: "raw", isRAW: true)] }
        library.add("burst", at: day) { $0.burst = "burst" }
        for id in ["copying", "other half", "passed", "free"] as [ItemID] { library.add(id, at: day) }
        // A lock does not undo what the user has done.
        library.progress[YearMonth(year: 2026, month: 3)] = MonthProgress(reviewed: ["passed"])
        #expect(review.months.map(\.left) == [["free"]])
        #expect(review.months.map(\.locked) == [4])
        #expect(review.months.map(\.reviewed) == [1])
    }

    @Test mutating func onlyMonthsWithSomethingLeftCountAsLeft() {
        library.queue.locks.copying = "locked"
        library.add("open", at: library.calendar.time(2026, 3, 1))
        library.add("done", at: library.calendar.time(2026, 2, 1))
        library.add("locked", at: library.calendar.time(2026, 1, 1))
        library.decide("done")
        #expect(review.months.count == 3)
        #expect(review.monthsLeft == 1)
    }

    @Test mutating func itemsWithoutADateAreCountedOnTheirOwn() {
        library.add("a")
        library.add("b")
        #expect(review.months.isEmpty)
        #expect(review.undated == 2)
        library.add("dated", at: library.calendar.time(2026, 3, 1))
        #expect(review.months.map(\.left) == [["dated"]])
        #expect(review.undated == 2)
    }

    @Test func undoAndAnEditInPhotosBringItemsBack() async throws {
        let stage = try await ReviewStage(.photo("a"), .photo("b", at: 100))
        let calendar = Calendar.inZone("GMT")
        func left() -> [[ItemID]] {
            MonthReview(
                rows: stage.rows, queue: stage.queue, progress: stage.engine.status.value.app.months, calendar: calendar
            ).months.map(\.left)
        }
        let month = YearMonth(try #require(stage.rows["a"]?.capturedAt), calendar: calendar)
        #expect(left() == [["a", "b"]])
        await stage.engine.setReviewed(true, ["a"], in: month)
        try await stage.engine.queue.delete("b", from: .months)
        #expect(left() == [[]])
        // The decision was made on what the photo showed before, so the month shows it again.
        stage.library.edit("b")
        await stage.deliver()
        #expect(left() == [["b"]])
        await stage.engine.setReviewed(false, ["a"], in: month)
        #expect(left() == [["a", "b"]])
    }

    @Test func randomLibrariesMatchANaiveRecount() {
        var random = ReviewLibrary.Random(seed: 3)
        for _ in 0..<300 {
            let library = ReviewLibrary.random(&random)
            let expected = library.dated(by: .month).map { rows in
                let passed = library.progress[YearMonth(rows[0].capturedAt!, calendar: library.calendar)]?.reviewed
                let done = rows.filter { row in
                    let decision = library.queue.decisions[row.id]
                    return passed?.contains(row.id) == true || decision != nil && decision?.stale == nil
                }
                let locked = rows.filter { library.isLocked($0) && !done.contains($0) }
                let left = rows.filter { !done.contains($0) && !locked.contains($0) }
                return (left: left.map(\.id), done: done.count, locked: locked.count)
            }
            let review = MonthReview(library)
            #expect(review.months.map(\.left) == expected.map(\.left))
            #expect(review.months.map(\.reviewed) == expected.map(\.done))
            #expect(review.months.map(\.locked) == expected.map(\.locked))
            #expect(review.monthsLeft == expected.filter { !$0.left.isEmpty }.count)
            #expect(review.undated == library.rows.values.filter { $0.capturedAt == nil }.count)
        }
    }
}

extension MonthReview {
    fileprivate init(_ library: ReviewLibrary) {
        self.init(rows: library.rows, queue: library.queue, progress: library.progress, calendar: library.calendar)
    }
}
