import SwiftUI
import UniformTypeIdentifiers

struct PetFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json, .commaSeparatedText]
    let bytes: Data
    init(_ bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw PetFailure.invalid }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

enum Transfers {
    private static func protect(_ text: String) -> String {
        let first = text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1)
        return ["=", "+", "-", "@", "'"].contains(String(first)) ? "'" + text : text
    }

    private static func unprotect(_ text: String) -> String {
        guard text.hasPrefix("'") else { return text }
        let tail = String(text.dropFirst())
        return protect(tail) == text ? tail : text
    }

    static func csv(_ data: PetData) -> Data {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var rows = [header.map { L($0) }]
        for entry in data.entries.sorted(by: { $0.date < $1.date }) {
            let drink = entry.drink
            rows.append(["drink", entry.recordedDay, formatter.string(from: entry.date), drink.title,
                         String(drink.ml), String(drink.abv), String(drink.price), String(entry.grams),
                         "", "", drink.id, entry.id.uuidString])
        }
        for key in data.restDays.sorted() {
            rows.append(["rest", key] + Array(repeating: "", count: 10))
        }
        for (key, item) in data.checkIns.sorted(by: { $0.key < $1.key }) {
            rows.append(["note", key, "", "", "", "", "", "", String(item.feeling), item.note, "", ""])
        }
        let text = rows.map { row in
            row.map { "\"" + protect($0).replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
                .joined(separator: ",")
        }.joined(separator: "\r\n")
        return Data(("\u{FEFF}" + text + "\r\n").utf8)
    }

    struct Preview {
        let value: PetData
        var overwrite: PetData? = nil
        var conflicts: [String] = []
    }

    enum ImportFailure: LocalizedError {
        case tooLarge

        var errorDescription: String? {
            L("CSV 超出限制。请拆分后导入，每份最多 16 MiB、50000 条记录，每个字段最多 64 KiB。")
        }
    }

    private static let byteLimit = 16 * 1024 * 1024
    private static let header = ["类型", "日期", "时间", "酒种", "容量 (ml)", "度数 (%)",
                                 "单价", "纯酒精 (g)", "体调", "备注", "drinkID", "entryID"]

    private static let bundles: [Bundle] = ["zh-Hans", "en", "ja"].compactMap { language in
        guard let path = Bundle.main.path(forResource: language, ofType: "lproj") else { return nil }
        return Bundle(path: path)
    }

    private static func translations(_ key: String) -> Set<String> {
        var values: Set<String> = [key, L(key)]
        for bundle in bundles { values.insert(bundle.localizedString(forKey: key, value: nil, table: nil)) }
        return values
    }

    private static let names = Dictionary(uniqueKeysWithValues: Catalog.drinks.map {
        ($0.id, translations($0.name))
    })

    private struct CSVReader {
        private var total = 0
        private var rowCount = 0
        private var row: [String] = []
        private var field: [UInt8] = []
        private var quoted = false
        private var closed = false
        private var parsed = PetData()
        private var recordIndex: [UUID: Int] = [:]
        private let seconds = ISO8601DateFormatter()
        private let fractional: ISO8601DateFormatter = {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter
        }()

        mutating func append(_ bytes: Data) throws {
            guard bytes.count <= byteLimit - total else { throw ImportFailure.tooLarge }
            let bom = total == 0 && bytes.starts(with: [0xEF, 0xBB, 0xBF])
            total += bytes.count
            for byte in bytes.dropFirst(bom ? 3 : 0) {
                if quoted {
                    if byte == 34 { quoted = false; closed = true }
                    else { field.append(byte) }
                } else {
                    switch byte {
                    case 44: try finishField()
                    case 13, 10:
                        if !row.isEmpty || !field.isEmpty || closed { try finishRow() }
                    case 34:
                        guard field.isEmpty || closed else { throw PetFailure.invalid }
                        if closed { field.append(byte) }
                        quoted = true
                        closed = false
                    default:
                        guard !closed else { throw PetFailure.invalid }
                        field.append(byte)
                    }
                }
                guard field.count <= 64 * 1024 else { throw ImportFailure.tooLarge }
            }
        }

        mutating func finish() throws -> PetData {
            guard !quoted else { throw PetFailure.invalid }
            if !row.isEmpty || !field.isEmpty || closed { try finishRow() }
            guard rowCount > 0 else { throw PetFailure.invalid }
            try parsed.validate()
            return parsed
        }

        private mutating func finishField() throws {
            guard row.count < header.count, let text = String(bytes: field, encoding: .utf8)
            else { throw PetFailure.invalid }
            row.append(unprotect(text))
            field.removeAll(keepingCapacity: true)
            closed = false
        }

        private mutating func finishRow() throws {
            try finishField()
            defer { row.removeAll(keepingCapacity: true) }
            guard row.count == header.count else { throw PetFailure.invalid }
            rowCount += 1
            if rowCount == 1 {
                for i in header.indices where !translations(header[i]).contains(row[i]) {
                    throw PetFailure.invalid
                }
                return
            }
            guard rowCount <= 50_001 else { throw ImportFailure.tooLarge }
            let key = row[1]
            guard Day.date(key, calendar: Day.keyCalendar) != nil else { throw PetFailure.invalid }
            switch row[0] {
            case "drink":
                guard let date = fractional.date(from: row[2]) ?? seconds.date(from: row[2]),
                      let ml = Double(row[4]), let abv = Double(row[5]), let price = Double(row[6]),
                      let id = UUID(uuidString: row[11]) else { throw PetFailure.invalid }
                var name = row[3]
                if names[row[10]]?.contains(name) == true, let original = Catalog.drinks.first(where: { $0.id == row[10] }) {
                    name = original.name
                }
                let drink = Drink(id: row[10], name: name, ml: ml, abv: abv, price: price)
                guard drink.valid else { throw PetFailure.invalid }
                let entry = DrinkEntry(id: id, date: date, drink: drink, recordedDay: key)
                if let index = recordIndex[id] {
                    guard parsed.entries[index] == entry else { throw PetFailure.invalid }
                } else {
                    recordIndex[id] = parsed.entries.count
                    parsed.entries.append(entry)
                }
            case "rest":
                parsed.restDays.insert(key)
            case "note":
                guard let feeling = Int(row[8]), (0...3).contains(feeling), row[9].count <= 10000
                else { throw PetFailure.invalid }
                let note = CheckIn(feeling: feeling, note: row[9])
                if let old = parsed.checkIns[key], old != note { throw PetFailure.invalid }
                parsed.checkIns[key] = note
            default: throw PetFailure.invalid
            }
        }
    }

    private static func preview(_ incoming: PetData, into base: PetData) throws -> Preview {
        try base.validate()
        let calendar = Day.calendar
        func day(_ entry: DrinkEntry) -> String { Day.key(entry.date, calendar: calendar) }
        let local = Dictionary(uniqueKeysWithValues: base.entries.indices.map { (base.entries[$0].id, $0) })
        let incomingIDs = Set(incoming.entries.map(\.id))
        let newStamps = incoming.restDays.subtracting(base.restDays)
        let stampOverDrinks = newStamps.intersection(base.entries.map(day))
        var drinksOverStamp = Set<String>()
        var edits = 0
        var changedDates = Set<String>()
        var changes: [DrinkEntry] = []
        for entry in incoming.entries {
            let target = day(entry)
            if let index = local[entry.id] {
                let old = base.entries[index]
                let sameTime = abs(old.date.timeIntervalSince(entry.date)) < 0.001
                if sameTime && old.drink == entry.drink && old.recordedDay == entry.recordedDay { continue }
                edits += 1
                changedDates.insert(day(old))
                changedDates.insert(target)
                if !sameTime, day(old) != target, base.restDays.contains(target) { drinksOverStamp.insert(target) }
            } else if base.restDays.contains(target) {
                drinksOverStamp.insert(target)
            }
            changes.append(entry)
        }
        let notes = incoming.checkIns.keys.filter { key in
            base.checkIns[key] != nil && base.checkIns[key] != incoming.checkIns[key]
        }
        var warnings: [String] = []
        if edits > 0 {
            warnings.append(L("同一杯的内容不同（%d）· %@", edits, changedDates.sorted().joined(separator: ", ")))
        }
        if !notes.isEmpty {
            warnings.append(L("体调或备注不同（%d）· %@", notes.count, notes.sorted().joined(separator: ", ")))
        }
        if !drinksOverStamp.isEmpty {
            warnings.append(L("导入的饮酒记录与本机休肝章冲突（%d 天）· %@",
                              drinksOverStamp.count, drinksOverStamp.sorted().joined(separator: ", ")))
        }
        if !stampOverDrinks.isEmpty {
            warnings.append(L("导入的休肝章与本机饮酒记录冲突（%d 天）· %@",
                              stampOverDrinks.count, stampOverDrinks.sorted().joined(separator: ", ")))
        }

        func combine(overwrite: Bool) throws -> PetData {
            var result = base
            let existing = Set(base.recipes.map(\.id))
            var missing = Set<String>()
            for entry in changes {
                if let index = local[entry.id] {
                    guard overwrite else { continue }
                    result.entries[index] = entry
                } else {
                    guard overwrite || !drinksOverStamp.contains(day(entry)) else { continue }
                    result.entries.append(entry)
                }
                let id = entry.drink.id
                if !Catalog.ids.contains(id), !existing.contains(id) { missing.insert(id) }
            }
            if overwrite {
                result.restDays.subtract(drinksOverStamp.subtracting(incoming.restDays))
                result.entries.removeAll { !incomingIDs.contains($0.id) && stampOverDrinks.contains(day($0)) }
                result.restDays.formUnion(newStamps)
            } else {
                result.restDays.formUnion(newStamps.subtracting(stampOverDrinks))
            }
            for (key, note) in incoming.checkIns where overwrite || result.checkIns[key] == nil {
                result.checkIns[key] = note
            }
            var latest: [String: DrinkEntry] = [:]
            for entry in result.entries where missing.contains(entry.drink.id) {
                if let old = latest[entry.drink.id], old.date > entry.date ||
                    (old.date == entry.date && old.id.uuidString >= entry.id.uuidString) { continue }
                latest[entry.drink.id] = entry
            }
            for key in latest.keys.sorted() {
                if let entry = latest[key] { result.recipes.append(entry.drink) }
            }
            if result.entries != base.entries { result.lastID = result.mostRecentID }
            try result.validate()
            return result
        }

        let kept = try combine(overwrite: false)
        let replaced: PetData? = warnings.isEmpty ? nil : (try combine(overwrite: true))
        return Preview(value: kept, overwrite: replaced, conflicts: warnings)
    }

    static func preview(_ bytes: Data, into base: PetData) throws -> Preview {
        var reader = CSVReader()
        try reader.append(bytes)
        return try preview(reader.finish(), into: base)
    }

    static func merge(_ bytes: Data, into base: PetData) throws -> PetData {
        try preview(bytes, into: base).value
    }

    static func read(_ url: URL, into base: PetData) throws -> Preview {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard url.pathExtension.lowercased() == "csv" else {
            return Preview(value: try Disk.decode(Data(contentsOf: url, options: .mappedIfSafe)))
        }
        let metadata = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard metadata.isRegularFile == true, let size = metadata.fileSize else { throw PetFailure.invalid }
        guard size <= byteLimit else { throw ImportFailure.tooLarge }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var reader = CSVReader()
        while let chunk = try handle.read(upToCount: 64 * 1024), !chunk.isEmpty {
            try reader.append(chunk)
        }
        return try preview(reader.finish(), into: base)
    }
}
