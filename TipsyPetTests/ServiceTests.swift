import XCTest
@testable import TipsyPet

final class ServiceTests: XCTestCase {
    private let drink = Drink(id: "sample", name: "Example", ml: 250, abv: 5, price: 4)

    private func time(_ hour: Int, _ minute: Int, day: Int = 15) throws -> Date {
        let date = DateComponents(year: 2026, month: 1, day: day, hour: hour, minute: minute)
        return try XCTUnwrap(Day.calendar.date(from: date))
    }

    func testSmallWidgetUsesLastDrinkAndRejectsRepeatedTap() throws {
        let date = try time(17, 30)
        var data = PetData()
        data.recipes = [drink]
        data.log(drink, at: Day.add(-1, to: date))
        data.setRest(true, on: date)
        let token = PetLogIntent.token(data, at: date)
        XCTAssertEqual(PetLogIntent.apply(to: &data, at: date, version: token, rest: false, small: true, pro: false), .saved)
        XCTAssertEqual(PetLogIntent.apply(to: &data, at: date.addingTimeInterval(1), version: token,
                                          rest: false, small: true, pro: false), .duplicate)
        XCTAssertEqual(PetLogIntent.apply(to: &data, at: date.addingTimeInterval(1), version: token,
                                          rest: false, small: true, pro: false, buttonID: "another"), .stale)
        XCTAssertEqual(PetLogIntent.apply(to: &data, at: date, version: token, rest: true, small: false, pro: true), .stale)
        XCTAssertEqual(data.entries(on: date).map(\.drink), [drink])
        XCTAssertFalse(data.restDays.contains(Day.key(date)))
    }

    func testPremiumWidgetAccessAndRestConflicts() throws {
        let date = try time(19, 0)
        var data = PetData()
        let token = PetLogIntent.token(data, at: date)
        XCTAssertEqual(PetLogIntent.apply(to: &data, at: date, version: token, rest: false, small: false, pro: false), .stale)
        XCTAssertEqual(PetLogIntent.apply(to: &data, at: date, version: token, rest: true, small: false, pro: false), .stale)
        XCTAssertEqual(PetLogIntent.apply(to: &data, at: date, version: token, rest: true, small: true, pro: true), .stale)
        XCTAssertEqual(data, PetData())
        XCTAssertEqual(PetLogIntent.apply(to: &data, at: date, version: token, rest: true, small: false, pro: true), .saved)
        XCTAssertEqual(data.streak(on: date), 1)
        let changed = PetLogIntent.token(data, at: date)
        XCTAssertEqual(PetLogIntent.apply(to: &data, at: date, version: changed, rest: false, small: false, pro: true), .saved)
        let afterLog = PetLogIntent.token(data, at: date)
        XCTAssertEqual(PetLogIntent.apply(to: &data, at: date, version: afterLog, rest: true, small: false, pro: true), .stale)
        XCTAssertTrue(data.restDays.isEmpty)
    }

    func testStaleWidgetRejectedAcrossFourAMAndServingChanges() throws {
        let date = try time(3, 59)
        let next = try time(4, 0)
        var data = PetData()
        data.recipes = [drink]
        data.log(drink, at: Day.add(-1, to: date))
        let token = PetLogIntent.token(data, at: date)
        XCTAssertEqual(PetLogIntent.apply(to: &data, at: next, version: token, rest: false, small: true, pro: false), .stale)
        data.recipes[0].name = "New"
        XCTAssertEqual(PetLogIntent.apply(to: &data, at: date, version: token, rest: false, small: true, pro: false), .stale)
        data.recipes[0] = drink
        data.recipes[0].ml = 330
        XCTAssertEqual(PetLogIntent.apply(to: &data, at: date, version: token, rest: false, small: true, pro: false), .stale)
        XCTAssertTrue(data.entries(on: date).isEmpty)
    }

    func testAppWriteIsNotMistakenForRepeatedWidgetTap() throws {
        let date = try time(17, 30)
        var data = PetData()
        let token = PetLogIntent.token(data, at: date)
        let serving = data.lastDrink
        let original = data.log(serving, at: date)
        XCTAssertEqual(PetLogIntent.apply(to: &data, at: date, version: token,
                                          rest: false, small: true, pro: false), .stale)
        XCTAssertEqual(data.entries, [original])
        let refreshed = PetLogIntent.token(data, at: date)
        XCTAssertEqual(PetLogIntent.apply(to: &data, at: date, version: refreshed,
                                          rest: false, small: true, pro: false), .saved)
        XCTAssertEqual(data.entries.count, 2)
    }

    func testMorningAndRestNoticesUseFourAMAndExactLocalMinutes() throws {
        let date = try time(3, 50)
        var data = PetData()
        XCTAssertTrue(Reminders.plan(data, from: date).isEmpty)
        data.settings.morningReminder = true
        data.settings.morningHour = 9
        data.settings.morningMinute = 5
        data.settings.restReminder = true
        data.settings.restHour = 18
        data.settings.restMinute = 37
        let first = try XCTUnwrap(Reminders.plan(data, from: date).first)
        XCTAssertEqual(first.date, try time(9, 5))
        XCTAssertEqual(first.route, "tipsypet://calendar?day=2026-01-14")
        XCTAssertEqual(first.title, L("有一条日记提醒"))
        XCTAssertTrue(first.body.isEmpty)
        XCTAssertNil(Reminders.triggerComponents(for: first).timeZone)

        data.log(drink, at: date.addingTimeInterval(-900))
        let next = try XCTUnwrap(Reminders.plan(data, from: date).first)
        XCTAssertEqual(next.date, try time(18, 37))
        XCTAssertEqual(next.route, "tipsypet://home")
        data.setRest(true, on: try time(16, 45))
        let afterRest = Reminders.plan(data, from: try time(17, 0), limit: 100)
        XCTAssertEqual(afterRest.first?.date, try time(18, 37, day: 16))
        XCTAssertEqual(afterRest.count, 64)
        XCTAssertEqual(Set(afterRest.map(\.id)).count, afterRest.count)
        XCTAssertTrue(Reminders.plan(data, from: date, limit: 0).isEmpty)
    }

    func testDeliveredNotificationsRespectPreviewAndRecordedDay() throws {
        var data = PetData()
        data.settings.morningReminder = true
        data.settings.restReminder = true
        data.settings.detailedReminders = true
        let notices = Reminders.plan(data, from: try time(8, 0), limit: 2)
        let morning = try XCTUnwrap(notices.first)
        let rest = try XCTUnwrap(notices.last)
        XCTAssertEqual(morning.title, L("昨天还没有记录"))
        func cleared(_ notice: Reminders.Notice, recorded: Set<String> = []) -> Bool {
            Reminders.shouldClearDelivered(id: notice.id, title: notice.title, body: notice.body,
                                          prefs: data.settings, recorded: recorded)
        }
        XCTAssertFalse(cleared(morning))
        XCTAssertTrue(cleared(morning, recorded: ["2026-01-14"]))
        XCTAssertFalse(cleared(morning, recorded: ["2026-01-15"]))
        data.settings.morningReminder = false
        XCTAssertTrue(cleared(morning))
        XCTAssertFalse(cleared(rest))
        data.settings.detailedReminders = false
        XCTAssertTrue(cleared(rest))
    }

    func testLateTapUsesTheOriginalMorningDayAndRejectsInvalidTargets() throws {
        var data = PetData()
        data.settings.morningReminder = true
        let sent = try time(8, 0)
        let later = try time(4, 1, day: 18)
        let notice = try XCTUnwrap(Reminders.plan(data, from: sent).first)
        let link = try XCTUnwrap(URL(string: notice.route))
        XCTAssertEqual(Reminders.calendarKey(for: link, at: later), "2026-01-14")
        for query in ["", "?day=2026-02-30", "?day=2026-01-19", "?day=2026-01-14&day=2026-01-15"] {
            let invalid = try XCTUnwrap(URL(string: "tipsypet://calendar" + query))
            XCTAssertNil(Reminders.calendarKey(for: invalid, at: later))
        }
    }

    func testWaterReminderDistinguishesBothOneThirtiesAtFallBack() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 11, day: 1, hour: 0, minute: 30)))
        var data = PetData()
        data.settings.waterReminder = true
        data.log(drink, at: start)
        for minutes in [60, 120] {
            data.settings.waterMinutes = minutes
            let notice = try XCTUnwrap(Reminders.plan(data, from: start).first)
            XCTAssertEqual(calendar.component(.hour, from: notice.date), 1)
            XCTAssertEqual(calendar.component(.minute, from: notice.date), 30)
            let components = Reminders.triggerComponents(for: notice)
            XCTAssertEqual(components.timeZone?.secondsFromGMT(), 0)
            XCTAssertEqual(components.date, start.addingTimeInterval(TimeInterval(minutes * 60)))
        }
    }

    func testPartyWaterReminderFollowsAcknowledgementAndStopsAtEnd() throws {
        let night = try time(23, 50)
        let water = try time(0, 5, day: 16)
        var data = PetData()
        data.settings.waterReminder = true
        data.settings.waterMinutes = 30
        try data.beginParty(at: night)
        let id = try XCTUnwrap(data.activeParty?.id)
        data.log(drink, at: night.addingTimeInterval(300))
        let first = try XCTUnwrap(Reminders.plan(data, from: night).first)
        XCTAssertEqual(first.date, try time(0, 20, day: 16))
        XCTAssertEqual(first.route, "tipsypet://party")
        try data.markWater(for: id, at: water)
        let updated = try XCTUnwrap(Reminders.plan(data, from: water).first)
        let activity = try XCTUnwrap(data.activeParty?.activityState(in: data))
        XCTAssertEqual(updated.date, try time(0, 35, day: 16))
        XCTAssertEqual(activity.nextWater, updated.date)
        XCTAssertTrue(Reminders.plan(data, from: updated.date).isEmpty)
        try data.finishParty(id, at: water.addingTimeInterval(60))
        XCTAssertTrue(Reminders.plan(data, from: water.addingTimeInterval(120)).isEmpty)
        data.log(drink, at: water.addingTimeInterval(240))
        let ordinary = try XCTUnwrap(Reminders.plan(data, from: water.addingTimeInterval(300)).first)
        XCTAssertEqual(ordinary.date, try time(0, 39, day: 16))
        XCTAssertEqual(ordinary.route, "tipsypet://home")
    }

    func testPartyTimelineAndActivityReflectBackfillsAndDeletesAcrossDays() throws {
        let start = try time(3, 30)
        let end = try time(4, 30)
        var data = PetData()
        data.settings.limit = 20
        data.log(drink, at: start.addingTimeInterval(-1))
        try data.beginParty(at: start)
        let session = try XCTUnwrap(data.activeParty)
        XCTAssertFalse(session.activityState(in: data).overLimit)
        data.log(drink, at: start)
        XCTAssertFalse(session.activityState(in: data).overLimit)
        data.log(drink, at: end)
        let state = session.activityState(in: data)
        XCTAssertEqual(state.cups, 2)
        XCTAssertEqual(state.grams, 20, accuracy: 0.0001)
        XCTAssertTrue(state.overLimit)
        try data.finishParty(session.id, at: end)
        XCTAssertNil(data.activeParty)
        data.log(drink, at: end.addingTimeInterval(1))
        let backfill = data.log(drink, at: start.addingTimeInterval(1800))
        let finished = try XCTUnwrap(data.parties.first)
        XCTAssertEqual(finished.entries(in: data).map(\.date), [start, backfill.date, end])
        XCTAssertEqual(finished.activityState(in: data).grams, 30, accuracy: 0.0001)
        data.delete(backfill.id)
        XCTAssertEqual(finished.activityState(in: data), state)
        XCTAssertNoThrow(try data.validate())
    }

    func testLiveActivityUsesCurrentPortraitAndReadsEarlierPayloads() throws {
        let data = Demo.make("party")
        let party = try XCTUnwrap(data.activeParty)
        let state = party.activityState(in: data)
        XCTAssertEqual(state.stage, data.stage(pro: true))
        XCTAssertEqual(state.outfit, data.visibleOutfit(pro: true))
        let old = Data(#"{"cups":1,"grams":8,"nextWater":0,"overLimit":false}"#.utf8)
        let decoded = try JSONDecoder().decode(PartyAttributes.ContentState.self, from: old)
        XCTAssertEqual(decoded.cups, 1)
        XCTAssertNil(decoded.stage)
        XCTAssertNil(decoded.outfit)
    }

    func testSessionActionsCannotOverwriteANewerParty() throws {
        let start = try time(20, 0)
        var data = PetData()
        try data.beginParty(at: start)
        let first = try XCTUnwrap(data.activeParty?.id)
        XCTAssertThrowsError(try data.beginParty(at: start))
        XCTAssertThrowsError(try data.markWater(for: first, at: start.addingTimeInterval(-1)))
        try data.markWater(for: first, at: start.addingTimeInterval(60))
        XCTAssertThrowsError(try data.finishParty(first, at: start))
        try data.finishParty(first, at: start.addingTimeInterval(120))
        XCTAssertThrowsError(try data.beginParty(at: start.addingTimeInterval(90)))
        let next = Day.add(1, to: start)
        try data.beginParty(at: next)
        XCTAssertThrowsError(try data.markWater(for: first, at: next))
        XCTAssertThrowsError(try data.finishParty(first, at: next))
        XCTAssertEqual(data.activeParty?.start, next)
        XCTAssertNil(data.activeParty?.lastWater)
    }
}
