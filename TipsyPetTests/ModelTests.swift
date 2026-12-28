import XCTest
@testable import TipsyPet

final class ModelTests: XCTestCase {
    private func calendar(_ id: String) -> Calendar {
        var calendar = Day.calendar
        calendar.timeZone = TimeZone(identifier: id)!
        return calendar
    }

    private func date(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }

    func testTravelTemporarilyHidesStampAndKeepsOriginalCheckInKey() throws {
        let tokyo = calendar("Asia/Tokyo")
        let shanghai = calendar("Asia/Shanghai")
        let time = date("2026-01-02T04:30:00+09:00")
        let later = date("2026-01-02T09:30:00+09:00")
        var raw = PetData()
        raw.restDays = ["2025-12-31", "2026-01-01"]
        let item = raw.log(Catalog.drinks[0], at: time, calendar: tokyo)
        XCTAssertEqual(item.recordedDay, "2026-01-02")
        let original = CheckIn(feeling: 0, note: "A")
        try raw.saveCheckIn(original, key: item.recordedDay, original: nil)
        let local = raw.current(at: later, calendar: shanghai)
        XCTAssertEqual(local.restDays, ["2025-12-31"])
        XCTAssertEqual(local.streak(on: later, calendar: shanghai), 0)
        XCTAssertTrue(local.hasCheckInSource("2026-01-02"))
        XCTAssertFalse(local.hasCheckInSource("2026-01-01"))
        var changed = item
        changed.drink.ml = 250
        raw.replace(changed, calendar: shanghai)
        raw.settings.haptics.toggle()
        let returned = try Disk.decode(JSONEncoder().encode(raw)).current(at: later, calendar: tokyo)
        XCTAssertEqual(returned.restDays, ["2025-12-31", "2026-01-01"])
        XCTAssertEqual(returned.entries.first?.recordedDay, item.recordedDay)
        XCTAssertEqual(returned.checkIns[item.recordedDay], original)
        var logged = raw
        logged.log(Catalog.drinks[1], at: time, calendar: shanghai)
        XCTAssertEqual(logged.restDays, ["2025-12-31"])
        changed.date = time.addingTimeInterval(60)
        raw.replace(changed, calendar: shanghai)
        XCTAssertEqual(raw.restDays, ["2025-12-31"])
        XCTAssertEqual(raw.entries.first?.recordedDay, "2026-01-01")
    }

    func testCheckInSaveAndDeleteCompareTheOriginalDraft() throws {
        let key = "2026-01-02"
        let old = CheckIn(feeling: 1, note: "A")
        let revised = CheckIn(feeling: 2, note: "B")
        var data = PetData()
        data.checkIns = [key: old, "2026-01-01": old]
        try data.saveCheckIn(revised, key: key, original: old)
        XCTAssertThrowsError(try data.saveCheckIn(old, key: key, original: old))
        XCTAssertThrowsError(try data.saveCheckIn(nil, key: key, original: old))
        XCTAssertEqual(data.checkIns[key], revised)
        try data.saveCheckIn(nil, key: key, original: revised)
        XCTAssertEqual(data.checkIns, ["2026-01-01": old])
    }

    func testFutureValuesWaitForCutoffAndDoNotBlockNewParty() throws {
        let now = Demo.date
        let later = now.addingTimeInterval(600)
        let tomorrow = Day.add(1, to: now)
        var raw = PetData()
        raw.log(Catalog.drinks[2], at: later)
        raw.restDays = [Day.key(tomorrow)]
        raw.checkIns[Day.key(tomorrow)] = CheckIn(feeling: 1, note: "Future")
        raw.parties = [Party(start: now.addingTimeInterval(-60), end: later)]
        XCTAssertNotNil(raw.futureSummary(at: now))
        raw.prepareRestore(at: now)
        let visible = raw.current(at: now)
        XCTAssertEqual(visible.grams(on: now), 0)
        XCTAssertEqual(visible.lastDrink.id, Catalog.drinks[0].id)
        XCTAssertTrue(visible.restDays.isEmpty)
        XCTAssertTrue(visible.checkIns.isEmpty)
        XCTAssertTrue(visible.parties.isEmpty)
        XCTAssertEqual(visible.parkedParties.count, 1)
        XCTAssertTrue(Insights(data: visible, period: .week, focus: now, now: now).isEmpty)
        let arrived = raw.current(at: later)
        XCTAssertEqual(arrived.entries.count, 1)
        XCTAssertEqual(arrived.parties.count, 1)
        XCTAssertEqual(arrived.lastDrink.id, Catalog.drinks[2].id)
        XCTAssertEqual(raw.current(at: tomorrow).restDays, raw.restDays)
        XCTAssertEqual(raw.current(at: tomorrow).checkIns, raw.checkIns)
        try raw.beginParty(at: now)
        XCTAssertNoThrow(try raw.validate())
        XCTAssertEqual(raw.current(at: later).parties.count, 1)
        XCTAssertEqual(raw.current(at: later).activeParty?.start, now)
        XCTAssertEqual(raw.current(at: later).parkedParties.count, 1)
    }

    func testRestoredSessionWaitsForConsentAndSkipsPause() throws {
        let start = Demo.date
        var data = PetData()
        try data.beginParty(at: start)
        let id = try XCTUnwrap(data.activeParty?.id)
        let first = data.log(Catalog.drinks[0], at: start)
        let future = data.log(Catalog.drinks[1], at: start.addingTimeInterval(3000))
        data.prepareRestore(at: start.addingTimeInterval(60))
        XCTAssertNil(data.activeParty)
        XCTAssertEqual(data.parties.last?.end, first.date)
        XCTAssertEqual(data.parties.last?.paused, true)
        data.log(Catalog.drinks[0], at: start.addingTimeInterval(120))
        let resume = start.addingTimeInterval(600)
        XCTAssertThrowsError(try data.resolvePause(id, resume: true, pro: false, at: resume))
        var free = data
        try free.resolvePause(id, resume: false, pro: false, at: resume)
        XCTAssertFalse(try XCTUnwrap(free.parties.first).paused)
        XCTAssertEqual(free.entries, data.entries)
        try data.resolvePause(id, resume: true, pro: true, at: resume)
        let latest = data.log(Catalog.drinks[0], at: resume)
        let current = data.current(at: resume)
        XCTAssertEqual(current.activeParty?.entries(in: current), [first, latest])
        XCTAssertTrue(data.entries.contains(future))
        XCTAssertNoThrow(try data.validate())
    }

    func testRolledBackClockLeavesFutureOpenSessionClosable() throws {
        let now = Demo.date
        var data = PetData()
        try data.beginParty(at: now.addingTimeInterval(600))
        data.organizeParties(at: now)
        let old = try XCTUnwrap(data.parkedParties.first)
        XCTAssertTrue(old.paused)
        try data.beginParty(at: now)
        try data.resolvePause(old.id, resume: false, pro: false, at: now)
        XCTAssertEqual(data.activeParty?.start, now)
        XCTAssertNoThrow(try data.validate())
    }

    @MainActor
    func testStaleHomeButtonAndPartyUndoRespectDisplayedTargets() {
        let store = PetStore(arguments: ["TipsyPet", "-demo", "home_sober"])
        let original = store.rawData
        store.setTodayRest(true, key: Day.key(Day.add(-1, to: store.now)))
        XCTAssertEqual(store.rawData, original)
        XCTAssertNotNil(store.message)
        store.logLast()
        XCTAssertTrue(store.canUndo)
        let start = store.now
        XCTAssertTrue(store.mutate { try $0.beginParty(at: start) })
        XCTAssertNil(store.partyUndo)
        XCTAssertFalse(store.canUndo)
        guard let id = store.data.activeParty?.id else { return XCTFail("Missing party") }
        store.logLast()
        XCTAssertEqual(store.partyUndo, store.data.entries.last)
        store.undo(in: UUID())
        XCTAssertNotNil(store.partyUndo)
        store.undo(in: id)
        XCTAssertNil(store.partyUndo)
        XCTAssertEqual(store.data.entries.count, original.entries.count + 1)
        _ = store.record(Catalog.drinks[0], at: Day.add(-1, to: start))
        XCTAssertNil(store.partyUndo)
        XCTAssertTrue(store.mutate { try $0.finishParty(id, at: start) })
        XCTAssertFalse(store.canUndo)
    }

    func testCatalogAndFormula() {
        XCTAssertGreaterThanOrEqual(Catalog.drinks.count, 30)
        XCTAssertEqual(Catalog.ids.count, Catalog.drinks.count)
        XCTAssertTrue(Catalog.drinks.allSatisfy { $0.valid && !$0.title.isEmpty })
        XCTAssertEqual(Catalog.drinks[0].grams, 20, accuracy: 0.0001)
        XCTAssertEqual(Catalog.drinks[11].grams, 21.6, accuracy: 0.0001)
        XCTAssertEqual(Drink(id: "a", name: "A", ml: 125, abv: 12.5, price: 0).grams, 12.5, accuracy: 0.0001)
    }

    func testTimeZonesYearMonthAndLeapDay() {
        let instant = date("2025-12-31T19:00:00Z")
        let japan = calendar("Asia/Tokyo")
        let china = calendar("Asia/Shanghai")
        XCTAssertEqual(Day.key(instant, calendar: japan), "2026-01-01")
        XCTAssertEqual(Day.key(instant.addingTimeInterval(-1), calendar: japan), "2025-12-31")
        XCTAssertEqual(Day.key(instant, calendar: china), "2025-12-31")
        XCTAssertEqual(Day.key(date("2024-03-01T03:59:59+08:00"), calendar: china), "2024-02-29")
        XCTAssertNil(Day.date("2026-02-29", calendar: japan))
        XCTAssertEqual(Day.date("2026-01-01", calendar: japan), instant)
        var data = PetData()
        data.log(Catalog.drinks[0], at: instant, calendar: japan)
        XCTAssertEqual(data.entries(on: instant.addingTimeInterval(-1), calendar: japan).count, 0)
        XCTAssertEqual(data.entries(on: instant.addingTimeInterval(-1), calendar: china).count, 1)
    }

    func testDayBoundariesAcrossSpringAndAutumn() {
        let cal = calendar("America/New_York")
        for (raw, key, hours) in [("2026-03-08T03:59:59-04:00", "2026-03-07", 23),
                                  ("2026-11-01T03:59:59-05:00", "2026-10-31", 25)] {
            let value = date(raw)
            let start = Day.start(value, calendar: cal)
            XCTAssertEqual(Day.key(value, calendar: cal), key)
            let next = Day.add(1, to: start, calendar: cal)
            XCTAssertEqual(next.timeIntervalSince(start), Double(hours * 3600), accuracy: 0.001)
            XCTAssertEqual(next, value.addingTimeInterval(1))
        }
    }

    func testIllustrationStatesAndDayAfter() {
        XCTAssertEqual(PetMood.resolve(grams: 0, previous: 0, rest: false), .sober)
        XCTAssertEqual(PetMood.resolve(grams: 29.99, previous: 42, rest: false), .tipsy)
        XCTAssertEqual(PetMood.resolve(grams: 30, previous: 0, rest: false), .drunk)
        XCTAssertEqual(PetMood.resolve(grams: 60, previous: 0, rest: false), .asleep)
        let cal = calendar("Asia/Tokyo")
        let then = date("2027-01-01T02:15:00+09:00")
        let today = date("2027-01-01T04:00:00+09:00")
        var data = PetData()
        data.log(Catalog.drinks[0], at: then, calendar: cal)
        let second = data.log(Catalog.drinks[0], at: then, calendar: cal)
        XCTAssertEqual(data.mood(on: today, calendar: cal), .hangover)
        data.delete(second.id)
        XCTAssertEqual(data.mood(on: today, calendar: cal), .sober)
        data.setRest(true, on: today, calendar: cal)
        XCTAssertEqual(data.mood(on: today, calendar: cal), .rest)
        data.setRest(true, on: then, calendar: cal)
        XCTAssertEqual(data.restDays, ["2027-01-01"])
    }

    func testOnlyStampedDaysGrowAndBackfillReversesProgress() {
        var data = PetData()
        let now = date("2026-01-02T09:00:00Z")
        let cal = calendar("Asia/Shanghai")
        for offset in 0..<6 {
            let day = Day.add(-offset, to: now, calendar: cal)
            data.setRest(true, on: day, calendar: cal)
            data.setRest(true, on: day, calendar: cal)
        }
        XCTAssertEqual(data.streak(on: now, calendar: cal), 6)
        XCTAssertEqual(data.streak(on: Day.add(1, to: now, calendar: cal), calendar: cal), 6)
        XCTAssertEqual(data.stage(pro: true), 3)
        XCTAssertEqual(data.stage(pro: false), 2)
        data.outfit = 6
        data.room = 1
        XCTAssertEqual(data.visibleOutfit(pro: true), 6)
        XCTAssertEqual(data.visibleRoom(pro: true), 1)
        XCTAssertEqual(data.visibleRoom(pro: false), 0)
        let backfill = data.log(Catalog.drinks[0], at: Day.add(-2, to: now, calendar: cal), calendar: cal)
        XCTAssertEqual(data.streak(on: now, calendar: cal), 2)
        XCTAssertEqual(data.stage(pro: true), 2)
        XCTAssertEqual(data.visibleOutfit(pro: true), 0)
        data.delete(backfill.id)
        XCTAssertEqual(data.restDays.count, 5)
        for _ in 0..<10 { data.log(Catalog.drinks[1], at: now, calendar: cal) }
        XCTAssertEqual(data.streak(on: now, calendar: cal), 0)
        XCTAssertEqual(data.restDays.count, 4)
        XCTAssertEqual(Growth.stage(days: 300, pro: true), 5)
        XCTAssertEqual(Growth.stage(days: 300, pro: false), 2)
        XCTAssertEqual(Growth.outfits.count, Growth.outfitNames.count)
        XCTAssertEqual(Growth.rooms.count, Growth.roomNames.count)
        XCTAssertEqual(Growth.stages.count, Growth.stageNames.count)
    }

    func testLatestServingFollowsRecordedTimeAndEdits() {
        var data = PetData()
        let current = Demo.date
        let older = Day.add(-1, to: current)
        let latest = data.log(Catalog.drinks[1], at: current)
        data.log(Catalog.drinks[2], at: older)
        XCTAssertEqual(data.lastDrink.id, Catalog.drinks[1].id)
        data.replace(DrinkEntry(id: latest.id, date: current, drink: Catalog.drinks[3]))
        XCTAssertEqual(data.lastDrink.id, Catalog.drinks[3].id)
        data.delete(latest.id)
        XCTAssertEqual(data.lastDrink.id, Catalog.drinks[2].id)
        data.settings.unitPrice = 23
        XCTAssertEqual(data.lastDrink.price, 23)
        XCTAssertEqual(data.entries.first?.drink.price, 5)
    }

    @MainActor
    func testUndoRemainsAvailableAfterDeletingTodaysOnlyDrink() throws {
        let store = PetStore(arguments: ["TipsyPet", "-demo", "home_sober"])
        store.setTodayRest(true, key: Day.key(store.now))
        XCTAssertFalse(store.canUndoDrinkChange)
        store.logLast()
        let entry = try XCTUnwrap(store.data.entries(on: store.now).first)
        XCTAssertTrue(store.delete(entry))
        XCTAssertTrue(store.data.entries(on: store.now).isEmpty)
        XCTAssertTrue(store.canUndoDrinkChange)
        store.undo()
        XCTAssertEqual(store.data.entries(on: store.now), [entry])
        XCTAssertFalse(store.canUndoDrinkChange)
    }

    @MainActor
    func testIsolatedDemoUndoRestoresStampAndKeepsSettings() {
        let store = PetStore(arguments: ["TipsyPet", "-demo", "home_rest"])
        let initial = store.data
        store.logLast()
        XCTAssertTrue(store.canUndo)
        XCTAssertFalse(store.data.restDays.contains(Day.key(store.now)))
        store.mutate { $0.settings.limit = 14 }
        store.undo()
        XCTAssertFalse(store.canUndo)
        XCTAssertEqual(store.data.restDays, initial.restDays)
        XCTAssertEqual(store.data.entries, initial.entries)
        XCTAssertEqual(store.data.settings.limit, 14)
    }
}
