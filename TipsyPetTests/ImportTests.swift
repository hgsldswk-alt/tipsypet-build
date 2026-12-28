import XCTest
@testable import TipsyPet

final class ImportTests: XCTestCase {
    func testMergeKeepsLocalEditsAndReportsBothDatesBeforeOverwrite() throws {
        let time = Demo.date.addingTimeInterval(0.123456)
        var csv = PetData()
        let first = csv.log(Catalog.drinks[0], at: time)
        let key = Day.key(time)
        csv.checkIns[key] = CheckIn(feeling: 1, note: "Old")
        var local = csv
        let next = Day.add(1, to: time)
        local.entries[0].drink.ml = 250
        local.entries[0].date = next
        local.entries[0].recordedDay = Day.key(next)
        local.checkIns[key] = CheckIn(feeling: 2, note: "Edited")
        let new = csv.log(Catalog.drinks[1], at: Day.add(2, to: time))

        let preview = try Transfers.preview(Transfers.csv(csv), into: local)
        XCTAssertEqual(preview.conflicts.count, 2)
        XCTAssertTrue(preview.conflicts[0].contains(key))
        XCTAssertTrue(preview.conflicts[0].contains(Day.key(next)))
        XCTAssertEqual(preview.value.entries.first, local.entries.first)
        XCTAssertEqual(preview.value.entries.last?.id, new.id)
        XCTAssertEqual(preview.value.checkIns, local.checkIns)
        let replaced = try XCTUnwrap(preview.overwrite)
        XCTAssertEqual(replaced.entries.first?.drink, first.drink)
        XCTAssertEqual(replaced.checkIns, csv.checkIns)
        XCTAssertEqual(try Transfers.merge(Transfers.csv(csv), into: replaced), replaced)
    }

    func testRestConflictsInBothDirectionsRequireAnExplicitOverwrite() throws {
        let first = Demo.date
        let second = Day.add(1, to: first)
        var local = PetData()
        local.log(Catalog.drinks[0], at: first)
        local.setRest(true, on: second)
        var csv = PetData()
        csv.setRest(true, on: first)
        csv.log(Catalog.drinks[1], at: second)

        let result = try Transfers.preview(Transfers.csv(csv), into: local)
        XCTAssertEqual(result.value, local)
        XCTAssertEqual(result.conflicts.count, 2)
        XCTAssertTrue(result.conflicts.contains { $0.contains(Day.key(first)) })
        XCTAssertTrue(result.conflicts.contains { $0.contains(Day.key(second)) })
        let replaced = try XCTUnwrap(result.overwrite)
        XCTAssertEqual(replaced.restDays, csv.restDays)
        XCTAssertEqual(replaced.entries, csv.entries)
    }

    func testRawDayAndStampSurviveCSVAndIdenticalRowsAreNoOps() throws {
        let time = Day.start(Demo.date).addingTimeInterval(-1800 + 0.123456)
        let key = Day.key(time)
        var source = PetData()
        source.log(Catalog.drinks[1], at: time)
        source.entries[0].recordedDay = Day.key(Demo.date)
        source.restDays.insert(key)
        source.checkIns[Day.key(Demo.date)] = CheckIn(feeling: 1, note: "OK")
        let bytes = Transfers.csv(source)
        let result = try Transfers.preview(bytes, into: source)
        XCTAssertTrue(result.conflicts.isEmpty)
        XCTAssertNil(result.overwrite)
        XCTAssertEqual(result.value, source)
        let copy = try Transfers.merge(bytes, into: PetData())
        XCTAssertEqual(copy.restDays, source.restDays)
        XCTAssertEqual(copy.entries[0].recordedDay, Day.key(Demo.date))
        XCTAssertEqual(copy.checkIns, source.checkIns)
        XCTAssertEqual(try Transfers.merge(bytes, into: copy), copy)
    }

    func testLatestRecipeWinsInEitherOrderWithoutChangingAnExistingRecipe() throws {
        let first = Drink(id: "pear", name: "Pear", ml: 100, abv: 5, price: 1)
        var latest = first
        latest.ml = 500
        var csv = PetData()
        csv.log(first, at: Demo.date)
        csv.log(latest, at: Demo.date.addingTimeInterval(60))
        let bytes = Transfers.csv(csv)
        let lines = String(decoding: bytes, as: UTF8.self).components(separatedBy: "\r\n")
        let reversed = Data([lines[0], lines[2], lines[1]].joined(separator: "\r\n").utf8)
        for file in [bytes, reversed] {
            let copy = try Transfers.merge(file, into: PetData())
            XCTAssertEqual(copy.recipes, [latest])
            XCTAssertEqual(copy.lastDrink.grams, 20, accuracy: 0.000001)
            var local = PetData()
            local.recipes = [first]
            XCTAssertEqual(try Transfers.merge(file, into: local).recipes, [first])
        }
    }

    func testLocaleAwareNumbersRejectAmbiguityAndInvalidGrouping() throws {
        let en = Locale(identifier: "en_US")
        let de = Locale(identifier: "de_DE")
        for locale in [en, de, Locale(identifier: "zh_CN"), Locale(identifier: "ja_JP")] {
            for invalid in ["1,000", "1.000", "1,2,3", "1..0", "12.3.4", "1e3", "$2", "NaN", "-1", ""] {
                XCTAssertNil(DecimalInput.number(invalid, locale: locale), invalid)
            }
            for value in [0.01, 5.125, 330, 1000, 1250.5, 1_000_000] {
                let display = DecimalInput.text(value, locale: locale)
                XCTAssertEqual(DecimalInput.number(display, locale: locale), value)
            }
        }
        XCTAssertEqual(DecimalInput.number("1,000.50", locale: en), 1000.5)
        XCTAssertEqual(DecimalInput.number("1.000,50", locale: de), 1000.5)
        XCTAssertEqual(DecimalInput.number("5,25", locale: de), 5.25)
        XCTAssertNil(DecimalInput.number("5,25", locale: en))
        XCTAssertNil(DecimalInput.number("1,00.50", locale: en))
        XCTAssertNil(DecimalInput.number("1,000.50", locale: de))
        let ml = try XCTUnwrap(DecimalInput.number("1000", locale: en))
        let item = Drink(id: "test", name: "Test", ml: ml, abv: 5, price: 0)
        XCTAssertEqual(item.grams, 40, accuracy: 0.000001)
    }

    func testCSVReaderHandlesSplitUTF8AndQuotedNewlinesAndRejectsOversizedFiles() throws {
        var source = PetData()
        for n in 0..<4 {
            let key = Day.key(Day.add(n, to: Demo.date))
            source.checkIns[key] = CheckIn(feeling: 0, note: String(repeating: "梨", count: 9500) + "\"\r\n✓")
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".csv")
        defer { try? FileManager.default.removeItem(at: url) }
        let bytes = Transfers.csv(source)
        XCTAssertGreaterThan(bytes.count, 64 * 1024)
        try bytes.write(to: url)
        let result = try Transfers.read(url, into: PetData())
        XCTAssertEqual(result.value.checkIns, source.checkIns)
        let file = try FileHandle(forWritingTo: url)
        try file.truncate(atOffset: 16 * 1024 * 1024 + 1)
        try file.close()
        XCTAssertThrowsError(try Transfers.read(url, into: PetData())) { error in
            XCTAssertTrue(error is Transfers.ImportFailure)
        }
    }

    func testCSVRejectsWrongHeaderBeforeParsingBodyAndCapsFieldSize() {
        let header = Transfers.csv(PetData())
        let long = Data(repeating: 65, count: 64 * 1024 + 1)
        XCTAssertThrowsError(try Transfers.merge(Data("bad\n".utf8) + long, into: PetData())) { error in
            XCTAssertTrue(error is PetFailure)
        }
        XCTAssertThrowsError(try Transfers.merge(header + long, into: PetData())) { error in
            XCTAssertTrue(error is Transfers.ImportFailure)
        }
    }
}
