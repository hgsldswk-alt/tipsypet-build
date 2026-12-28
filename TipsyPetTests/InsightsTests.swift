import XCTest
@testable import TipsyPet

final class InsightsTests: XCTestCase {
    private let sample = Drink(id: "sample", name: "A", ml: 250, abv: 5, price: 6)
    private let small = Drink(id: "small", name: "B", ml: 125, abv: 5, price: 0)

    private func calendar(_ zone: String = "Asia/Tokyo") -> Calendar {
        var cal = Day.calendar
        cal.timeZone = TimeZone(identifier: zone)!
        return cal
    }

    private func date(_ raw: String) -> Date {
        ISO8601DateFormatter().date(from: raw)!
    }

    func testPartyOnlyPreviousWeekStillHasAReport() {
        let cal = calendar()
        let start = date("2026-03-02T03:50:00+09:00")
        let entry = date("2026-03-02T04:05:00+09:00")
        let now = date("2026-03-02T04:10:00+09:00")
        var data = PetData()
        data.settings.limit = 9
        data.parties = [Party(start: start, end: now)]
        data.log(sample, at: entry, calendar: cal)
        let before = Insights(data: data, period: .week, focus: start, now: now, calendar: cal)
        XCTAssertEqual(before.cups, 0)
        XCTAssertEqual(before.restCount, 0)
        XCTAssertEqual(before.parties, 1)
        XCTAssertEqual(before.partiesOverLimit, 1)
        XCTAssertFalse(before.isEmpty)
        let after = Insights(data: data, period: .week, focus: now, now: now, calendar: cal)
        XCTAssertEqual(after.cups, 1)
        XCTAssertEqual(after.parties, 0)
        XCTAssertEqual(after.partiesOverLimit, 0)
    }

    func testThirtyGramsReachesButDoesNotExceedLimit() throws {
        let now = Demo.date
        var data = PetData()
        data.settings.limit = 30
        try data.beginParty(at: now)
        let party = try XCTUnwrap(data.activeParty)
        for id in ["highball", "baijiu"] {
            data.log(try XCTUnwrap(Catalog.drinks.first { $0.id == id }), at: now)
        }
        func report() -> Insights { Insights(data: data, period: .week, focus: now, now: now) }
        XCTAssertEqual(report().grams, 30, accuracy: 1e-10)
        XCTAssertTrue(party.activityState(in: data).overLimit)
        XCTAssertTrue(GramThreshold.reached(30 - 1e-12, 30))
        XCTAssertFalse(GramThreshold.reached(30 - 1e-6, 30))
        XCTAssertEqual(report().overLimit, 0)
        XCTAssertEqual(report().partiesOverLimit, 0)
        data.log(Drink(id: "trace", name: "Test", ml: 1, abv: 0.01, price: 0), at: now)
        XCTAssertEqual(report().overLimit, 1)
        XCTAssertEqual(report().partiesOverLimit, 1)
    }

    func testWeekAcrossNewYearUsesFourOClockAndExclusiveEnd() {
        let cal = calendar()
        let start = date("2025-12-29T04:00:00+09:00")
        let end = date("2026-01-05T04:00:00+09:00")
        let focus = date("2026-01-01T02:00:00+09:00")
        var data = PetData()
        data.log(sample, at: start.addingTimeInterval(-1), calendar: cal)
        data.log(sample, at: start, calendar: cal)
        data.log(small, at: end.addingTimeInterval(-1), calendar: cal)
        data.log(sample, at: end, calendar: cal)
        data.restDays = ["2025-12-30", "2026-01-01", "2026-01-03"]
        let report = Insights(data: data, period: .week, focus: focus, now: end, calendar: cal)
        XCTAssertEqual(report.range.start, start)
        XCTAssertEqual(report.range.end, end)
        XCTAssertEqual(report.points.count, 7)
        XCTAssertEqual(report.points.map(\.cups), [1, 0, 0, 0, 0, 0, 1])
        XCTAssertEqual(report.cups, 2)
        XCTAssertEqual(report.grams, 15, accuracy: 0.00001)
        XCTAssertEqual(report.restCount, 3)
        XCTAssertEqual(report.restsPerWeek, 3)
        XCTAssertEqual(report.spending, 6)
        XCTAssertEqual(report.energy, 105, accuracy: 0.00001)
        XCTAssertEqual(report.mostCommonWeekdays, [0, 1])
    }

    func testBackfillEditDeleteAndUnitPriceSnapshots() throws {
        let cal = calendar()
        let monday = date("2026-03-02T20:00:00+09:00")
        let tuesday = Day.add(1, to: monday, calendar: cal)
        let wednesday = Day.add(2, to: monday, calendar: cal)
        var data = PetData()
        data.settings.unitPrice = 13
        data.settings.limit = 15
        data.restDays = ["2026-03-02", "2026-03-03", "2026-03-04"]
        let first = data.log(sample, at: monday, calendar: cal)
        let second = data.log(sample, at: monday.addingTimeInterval(3600), calendar: cal)
        data.log(small, at: monday.addingTimeInterval(6000), calendar: cal)

        func report() -> Insights {
            Insights(data: data, period: .week, focus: monday, now: wednesday, calendar: cal)
        }
        let before = report()
        XCTAssertEqual(before.coveredDays, 3)
        XCTAssertEqual(before.points.filter(\.future).count, 4)
        XCTAssertEqual(before.cups, 3)
        XCTAssertEqual(before.overLimit, 1)
        XCTAssertEqual(before.drinkDays, 1)
        XCTAssertEqual(before.highest, 25, accuracy: 0.00001)
        XCTAssertEqual(before.weekdays[1], 1)
        XCTAssertEqual(before.mix.map(\.count), [2, 1])
        XCTAssertEqual(before.spending, 12)
        XCTAssertEqual(before.savings, 26)
        XCTAssertEqual(try XCTUnwrap(before.savedEnergy), 2 * 25 / 3.0 * 7, accuracy: 0.00001)

        var moved = second
        moved.date = tuesday
        data.replace(moved, calendar: cal)
        XCTAssertEqual(report().overLimit, 0)
        XCTAssertEqual(report().restCount, 1)
        XCTAssertEqual(report().drinkDays, 2)
        data.delete(first.id)
        data.delete(second.id)
        XCTAssertEqual(report().mix.map(\.id), ["B"])
        XCTAssertEqual(report().cups, 1)
        XCTAssertEqual(report().spending, 0)
        XCTAssertEqual(report().savings, 13)
        XCTAssertEqual(try XCTUnwrap(report().savedEnergy), 35, accuracy: 0.00001)
    }

    func testLeapMonthIncludesLateNightButIgnoresFuture() {
        let cal = calendar()
        let now = date("2024-03-01T03:50:00+09:00")
        var data = PetData()
        data.log(sample, at: now.addingTimeInterval(-60), calendar: cal)
        data.log(small, at: now.addingTimeInterval(60), calendar: cal)
        data.restDays = ["2024-01-31", "2024-02-01", "2024-02-15", "2024-03-01"]
        let month = Insights(data: data, period: .month, focus: now, now: now, calendar: cal)
        XCTAssertEqual(month.points.count, 29)
        XCTAssertEqual(month.restCount, 2)
        XCTAssertEqual(month.cups, 1)
        XCTAssertEqual(month.points.last?.cups, 1)
        XCTAssertEqual(month.range.end, date("2024-03-01T04:00:00+09:00"))
        let year = Insights(data: data, period: .year, focus: now, now: now, calendar: cal)
        XCTAssertEqual(year.points.count, 12)
        XCTAssertEqual(year.points[1].cups, 1)
        XCTAssertEqual(year.points[1].restCount, 2)
        XCTAssertTrue(year.points[2].future)
        XCTAssertEqual(year.restCount, 3)
        XCTAssertEqual(year.coveredDays, 60)
    }

    func testSameInstantFallsInDifferentLocalYears() {
        let focus = date("2026-01-02T12:00:00Z")
        var data = PetData()
        data.log(sample, at: date("2025-12-31T19:30:00Z"))
        let tokyo = Insights(data: data, period: .year, focus: focus, now: focus, calendar: calendar())
        let london = Insights(data: data, period: .year, focus: focus, now: focus, calendar: calendar("Europe/London"))
        XCTAssertEqual(tokyo.cups, 1)
        XCTAssertEqual(tokyo.weekdays[4], 1)
        XCTAssertEqual(london.cups, 0)
        XCTAssertTrue(london.mostCommonWeekdays.isEmpty)
    }

    func testDSTWeekAndPartySpanningBoundaryAreNotDoubleCounted() {
        let cal = calendar("America/Los_Angeles")
        let start = date("2026-03-08T03:45:00-07:00")
        let end = date("2026-03-08T04:15:00-07:00")
        var data = PetData()
        data.settings.limit = 15
        data.parties = [Party(start: start, end: end)]
        data.log(sample, at: start, calendar: cal)
        data.log(sample, at: end, calendar: cal)
        let report = Insights(data: data, period: .week, focus: end, now: end, calendar: cal)
        XCTAssertEqual(report.range.duration, 167 * 3600, accuracy: 0.1)
        XCTAssertEqual(report.points.count, 7)
        XCTAssertEqual(report.points.suffix(2).map(\.cups), [1, 1])
        XCTAssertTrue(report.points.allSatisfy { cal.component(.hour, from: $0.id) == 4 })
        XCTAssertEqual(report.overLimit, 0)
        XCTAssertEqual(report.parties, 1)
        XCTAssertEqual(report.partiesOverLimit, 1)
    }

    func testNoHistoryDoesNotInventCalories() {
        let now = date("2026-01-01T04:00:00+09:00")
        var data = PetData()
        data.restDays.insert("2026-01-01")
        let report = Insights(data: data, period: .week, focus: now, now: now, calendar: calendar())
        XCTAssertEqual(report.savings, data.settings.unitPrice)
        XCTAssertNil(report.savedEnergy)
        XCTAssertEqual(report.energy, 0)
        XCTAssertEqual(report.drinkDays, 0)
    }

    func testPartiesUseStartPeriodAndIgnoreDrinksBetweenSessions() {
        let cal = calendar()
        let previous = date("2026-11-30T23:00:00+09:00")
        let first = date("2026-12-01T22:00:00+09:00")
        let last = date("2026-12-31T23:00:00+09:00")
        let now = date("2027-01-01T09:00:00+09:00")
        var data = PetData()
        data.settings.limit = 15
        data.parties = [
            Party(start: previous, end: previous.addingTimeInterval(6 * 3600)),
            Party(start: first, end: first.addingTimeInterval(3600)),
            Party(start: last, end: last.addingTimeInterval(6 * 3600))
        ]
        data.log(sample, at: last, calendar: cal)
        data.log(sample, at: first, calendar: cal)
        data.log(sample, at: first.addingTimeInterval(3601), calendar: cal)
        data.log(sample, at: last.addingTimeInterval(6 * 3600), calendar: cal)
        let month = Insights(data: data, period: .month, focus: first, now: now, calendar: cal)
        XCTAssertEqual(month.cups, 3)
        XCTAssertEqual(month.parties, 2)
        XCTAssertEqual(month.partiesOverLimit, 1)
        let next = Insights(data: data, period: .year, focus: now, now: now, calendar: cal)
        XCTAssertEqual(next.cups, 1)
        XCTAssertEqual(next.parties, 0)
        XCTAssertEqual(next.partiesOverLimit, 0)
    }
}
