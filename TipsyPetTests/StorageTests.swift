import XCTest
@testable import TipsyPet

final class StorageTests: XCTestCase {
    private func temporary() -> Disk {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return Disk(root: root)
    }

    func testSevenSnapshotsAndRestoringAfterConcurrentChange() throws {
        let disk = temporary()
        let day = Demo.date
        XCTAssertEqual(try disk.load(), PetData())
        for n in 0..<10 {
            let now = Day.add(n, to: day)
            try disk.write(now: now) { $0.log(Catalog.drinks[0], at: now) }
            try disk.snapshot(now: now)
        }
        let names = try disk.snapshotNames()
        XCTAssertEqual(names.count, 7)
        XCTAssertEqual(names.first, Day.key(Day.add(9, to: day)) + ".json")
        XCTAssertEqual(names.last, Day.key(Day.add(3, to: day)) + ".json")
        XCTAssertThrowsError(try disk.snapshotData("../records.json"))
        let old = try disk.snapshotData(try XCTUnwrap(names.last))
        let before = try disk.load()
        let preview = try disk.original()
        XCTAssertEqual(before.entries.count, 10)
        let later = Day.add(10, to: day)
        let current = try disk.write(now: later) { $0.setRest(true, on: later) }
        XCTAssertThrowsError(try disk.restore(old, expected: preview, now: later))
        XCTAssertEqual(try disk.load(), current)
        _ = try disk.restore(old, expected: disk.original(), now: later)
        XCTAssertEqual(try disk.load(), old)
        XCTAssertEqual(try disk.snapshotNames().count, 7)
    }

    func testInvalidFilesDoNotWipeCurrentData() throws {
        let disk = temporary()
        let current = try disk.write { $0.settings.weeklyRest = 2 }
        var bad = current
        bad.settings.weeklyRest = 8
        XCTAssertThrowsError(try disk.restore(bad, expected: disk.original()))
        XCTAssertThrowsError(try disk.write { $0.restDays.insert("2026-02-30") })
        XCTAssertThrowsError(try disk.write { $0.checkIns["2026-04-01"] = CheckIn(feeling: 4, note: "") })
        XCTAssertThrowsError(try disk.write { $0.settings.weight = .nan })
        XCTAssertEqual(try disk.load(), current)
        let file = disk.root.appendingPathComponent("records.json")
        let bytes = Data("{".utf8)
        try bytes.write(to: file)
        XCTAssertThrowsError(try disk.write { $0.outfit = 1 })
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        XCTAssertThrowsError(try disk.snapshot())
        XCTAssertThrowsError(try disk.load()) { error in
            guard case PetFailure.damaged = error else { return XCTFail("Expected decode failure") }
        }
    }

    func testReadSettingsWriteDailySnapshotAndRestoreKeepOriginalStamps() throws {
        let disk = temporary()
        let date = Demo.date
        let key = Day.key(date)
        var raw = PetData()
        raw.entries = [DrinkEntry(date: date, drink: Catalog.drinks[0], recordedDay: Day.key(Day.add(1, to: date)))]
        raw.restDays.insert(key)
        _ = try disk.restore(raw, expected: disk.original(), now: date)
        XCTAssertEqual(try disk.load(), raw)
        let changed = try disk.write(now: date) { $0.settings.haptics.toggle() }
        XCTAssertEqual(try disk.snapshotData(key + ".json"), raw)
        XCTAssertEqual(changed.restDays, raw.restDays)
        XCTAssertTrue(String(decoding: Transfers.csv(changed), as: UTF8.self).contains("\"rest\",\"\(key)\""))
        _ = try disk.restore(PetData(), expected: disk.original(), now: date)
        let copy = try XCTUnwrap(disk.rollbackCopies().first)
        XCTAssertEqual(try disk.snapshotData(copy.id), changed)
    }

    func testRestoreCopiesWithIdenticalTimestampsKeepLastThreeAndLeaveDailyAlone() throws {
        let disk = temporary()
        let now = Demo.date
        let daily = try disk.write(now: now) { $0.settings.weeklyRest = 0 }
        let original = try disk.write(now: now) { $0.settings.weeklyRest = 6 }
        var item = PetData()
        for goal in 1...4 {
            item.settings.weeklyRest = goal
            _ = try disk.restore(item, expected: disk.original(), now: now)
            if goal == 2 {
                let copies = try disk.rollbackCopies()
                XCTAssertEqual(copies.count, 2)
                let first = try XCTUnwrap(copies.last)
                XCTAssertEqual(try disk.snapshotData(first.id), original)
            }
        }
        let copies = try disk.rollbackCopies()
        XCTAssertEqual(try copies.map { try disk.snapshotData($0.id).settings.weeklyRest }, [3, 2, 1])
        XCTAssertEqual(Set(copies.map(\.id)).count, 3)
        XCTAssertEqual(try disk.snapshotNames(), [Day.key(now) + ".json"])
        XCTAssertEqual(try disk.snapshotData(Day.key(now) + ".json"), daily)
        let same = try disk.load()
        _ = try disk.restore(same, expected: disk.original(), now: now)
        XCTAssertEqual(try disk.rollbackCopies().map(\.id), copies.map(\.id))
        let previous = try disk.snapshotData(XCTUnwrap(copies.first).id)
        XCTAssertEqual(try disk.restore(previous, expected: disk.original(), now: now), previous)
        XCTAssertEqual(try disk.rollbackCopies().count, 3)
    }

    func testCorruptFileMustMatchPreviewAndIsArchivedByteForByte() throws {
        let disk = temporary()
        let missing = try disk.original()
        guard case .missing = missing else { return XCTFail("Expected missing file") }
        let file = disk.root.appendingPathComponent("records.json")
        try Data([0xff, 0x00, 0x61]).write(to: file)
        let stale = try disk.original()
        guard case .damaged = stale else { return XCTFail("Expected damaged file") }
        let current = Data([0xff, 0x00, 0x62])
        try current.write(to: file)
        XCTAssertThrowsError(try disk.restore(PetData(), expected: missing))
        XCTAssertThrowsError(try disk.restore(PetData(), expected: stale)) { error in
            guard case PetFailure.conflict = error else { return XCTFail("Expected preview conflict") }
        }
        XCTAssertEqual(try Data(contentsOf: file), current)
        _ = try disk.restore(PetData(), expected: disk.original())
        XCTAssertEqual(try disk.load(), PetData())
        let directory = disk.root.appendingPathComponent("Damaged")
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 1)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(files.first)), current)
        XCTAssertTrue(try disk.snapshotNames().isEmpty)
        XCTAssertTrue(try disk.rollbackCopies().isEmpty)
    }

    func testUnreadableFileAndFailedPreservationBothBlockReplacement() throws {
        let disk = temporary()
        let missing = try disk.original()
        let file = disk.root.appendingPathComponent("records.json")
        let files = FileManager.default
        try files.createDirectory(at: file, withIntermediateDirectories: false)
        XCTAssertThrowsError(try disk.original()) { error in
            guard case PetFailure.unreadable = error else { return XCTFail("Expected I/O failure") }
        }
        XCTAssertThrowsError(try disk.restore(PetData(), expected: missing))
        XCTAssertThrowsError(try disk.write { $0.settings.haptics.toggle() })
        try files.removeItem(at: file)
        let broken = Data("{".utf8)
        try broken.write(to: file)
        let preview = try disk.original()
        try Data().write(to: disk.root.appendingPathComponent("Damaged"))
        XCTAssertThrowsError(try disk.restore(PetData(), expected: preview))
        XCTAssertEqual(try Data(contentsOf: file), broken)
    }

    func testMissingAndValidEmptyFilesAreDifferentPreviews() throws {
        let disk = temporary()
        let missing = try disk.original()
        let file = disk.root.appendingPathComponent("records.json")
        let valid = try JSONEncoder().encode(PetData())
        try valid.write(to: file)
        XCTAssertThrowsError(try disk.restore(PetData(), expected: missing))
        let previous = try disk.original()
        let changed = valid + Data(" ".utf8)
        try changed.write(to: file)
        XCTAssertThrowsError(try disk.restore(PetData(), expected: previous))
        XCTAssertEqual(try Data(contentsOf: file), changed)
    }

    func testGroupTransactionsSerializeWriters() throws {
        let disk = temporary()
        let time = Demo.date
        DispatchQueue.concurrentPerform(iterations: 12) { index in
            do {
                try disk.write(now: time) { value in
                    value.log(Catalog.drinks[index], at: time.addingTimeInterval(Double(index)))
                }
            } catch { XCTFail(error.localizedDescription) }
        }
        let saved = try disk.load()
        XCTAssertEqual(saved.entries.count, 12)
        XCTAssertEqual(Set(saved.entries.map(\.id)).count, 12)
        XCTAssertEqual(saved.lastDrink.id, Catalog.drinks[11].id)
    }

    func testFullBackupAndCSVPreserveTextAndDoNotDuplicate() throws {
        let drink = Drink(id: "pear", name: "=P,\"ear\"", ml: 245.5, abv: 3.2, price: 8.7)
        var value = Demo.make("party")
        value.recipes.append(drink)
        let entry = value.log(drink, at: Demo.date)
        let key = Day.key(Demo.date)
        let note = CheckIn(feeling: 2, note: "'Test,\r\n\"note\"\n梨 🍐")
        value.checkIns[key] = note
        let decoded = try Disk.decode(JSONEncoder().encode(value))
        XCTAssertEqual(decoded, value)
        let csv = Transfers.csv(value)
        XCTAssertTrue(String(decoding: csv, as: UTF8.self).contains("'=P,"))
        let copy = try Transfers.merge(csv, into: PetData())
        XCTAssertEqual(copy.entries.count, value.entries.count)
        XCTAssertEqual(copy.entries.first(where: { $0.id == entry.id })?.drink, drink)
        XCTAssertEqual(copy.restDays, value.restDays)
        XCTAssertEqual(copy.checkIns, value.checkIns)
        XCTAssertEqual(copy.checkIns[key], note)
        XCTAssertEqual(try Transfers.merge(csv, into: copy), copy)
        XCTAssertThrowsError(try Transfers.merge(Data("broken".utf8), into: copy))
        XCTAssertThrowsError(try Transfers.merge(csv + Data("\"".utf8), into: copy))
    }

    func testValidationRejectsDuplicateIDsAndOverlappingParties() throws {
        var value = PetData()
        let entry = value.log(Catalog.drinks[1], at: Demo.date)
        value.entries.append(entry)
        XCTAssertThrowsError(try value.validate())
        value.entries.removeLast()
        value.parties = [Party(start: Demo.date.addingTimeInterval(-60), end: Demo.date), Party(start: Demo.date)]
        XCTAssertThrowsError(try value.validate())
        value.parties.removeLast()
        XCTAssertNoThrow(try value.validate())
    }

    func testParkedPartyCanOverlapButNeedsValidBoundsAndUniqueID() throws {
        let now = Demo.date
        var value = PetData()
        value.parties = [Party(start: now)]
        value.parkedParties = value.parties
        XCTAssertThrowsError(try value.validate())
        value.parkedParties = [Party(start: now, end: now.addingTimeInterval(90), paused: true)]
        XCTAssertNoThrow(try value.validate())
        value.parkedParties[0].pauses = [DateInterval(start: now, duration: 91)]
        XCTAssertThrowsError(try value.validate())
        value.parkedParties[0].pauses = [DateInterval(start: now, duration: 10)]
        XCTAssertNoThrow(try value.validate())
        value.parkedParties[0].end = nil
        XCTAssertThrowsError(try value.validate())
    }
}
