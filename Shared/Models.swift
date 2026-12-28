import Foundation

enum Day {
    static let keyCalendar: Calendar = {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }()

    static var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.locale = .current
        value.timeZone = .current
        value.firstWeekday = 2
        value.minimumDaysInFirstWeek = 4
        return value
    }

    static func start(_ date: Date, calendar: Calendar = Day.calendar) -> Date {
        let base = calendar.component(.hour, from: date) < 4 ? add(-1, to: date, calendar: calendar) : date
        return calendar.date(bySettingHour: 4, minute: 0, second: 0, of: base) ?? calendar.startOfDay(for: base)
    }

    static func add(_ days: Int, to date: Date, calendar: Calendar = Day.calendar) -> Date {
        calendar.date(byAdding: .day, value: days, to: date) ?? date
    }

    static func key(_ date: Date, calendar: Calendar = Day.calendar) -> String {
        var parts = calendar.dateComponents([.year, .month, .day, .hour], from: date)
        if (parts.hour ?? 0) < 4 {
            parts = calendar.dateComponents([.year, .month, .day], from: add(-1, to: date, calendar: calendar))
        }
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func date(_ key: String, calendar: Calendar = Day.calendar) -> Date? {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard key.utf8.count == 10, p.count == 3, (1900...9999).contains(p[0]),
              let date = calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 4)),
              Self.key(date, calendar: calendar) == key else { return nil }
        return date
    }
}

enum GramThreshold {
    private static let tolerance = 1e-9
    static func reached(_ grams: Double, _ limit: Double) -> Bool { grams >= limit - tolerance }
    static func exceeded(_ grams: Double, _ limit: Double) -> Bool { grams > limit + tolerance }
}

enum PetMood: String, CaseIterable {
    case welcome, sober, tipsy, drunk, asleep, rest, hangover

    static func resolve(grams: Double, previous: Double, rest: Bool) -> Self {
        if GramThreshold.reached(grams, 60) { return .asleep }
        if GramThreshold.reached(grams, 30) { return .drunk }
        if grams > 0 { return .tipsy }
        if rest { return .rest }
        return GramThreshold.reached(previous, 30) ? .hangover : .sober
    }

    var title: String {
        switch self {
        case .welcome: return L("小兽在招手")
        case .sober, .hangover: return L("今天暂无记录")
        case .tipsy: return L("小兽脸红了")
        case .drunk: return L("小兽晕乎乎的")
        case .asleep: return L("小兽睡着了")
        case .rest: return L("小兽在过休肝日")
        }
    }
}

struct Settings: Codable, Equatable {
    var weeklyRest = 4
    var limit = 20.0
    var unitPrice = 5.0
    var sex = 0
    var weight: Double?
    var appearance = 0
    var haptics = true
    var restReminder = false
    var restHour = 18
    var restMinute = 0
    var morningReminder = false
    var morningHour = 9
    var morningMinute = 0
    var waterReminder = false
    var waterMinutes = 30
    var detailedReminders = false
}

struct Drink: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var ml: Double
    var abv: Double
    var price: Double
    var grams: Double { ml * (abv / 100) * 0.8 }
    var title: String {
        if let original = Catalog.drinks.first(where: { $0.id == id }), original.name == name { return L(name) }
        return name
    }
    var icon: String { Catalog.icon(for: id) }
}

struct DrinkEntry: Codable, Identifiable, Hashable {
    var id: UUID
    var date: Date
    var drink: Drink
    var recordedDay: String

    init(id: UUID = UUID(), date: Date, drink: Drink, recordedDay: String? = nil) {
        self.id = id
        self.date = date
        self.drink = drink
        self.recordedDay = recordedDay ?? Day.key(date)
    }

    var grams: Double { drink.grams }
}

struct CheckIn: Codable, Equatable {
    var feeling: Int
    var note: String
}

struct Party: Codable, Identifiable, Equatable {
    var id = UUID()
    var start: Date
    var end: Date?
    var lastWater: Date?
    var paused = false
    var pauses: [DateInterval] = []

    func isFuture(at now: Date) -> Bool {
        start > now || (end ?? start) > now || (lastWater ?? start) > now || (pauses.last?.end ?? start) > now
    }

    func includes(_ date: Date) -> Bool {
        date >= start && date <= (end ?? .distantFuture)
            && !pauses.contains { date > $0.start && date < $0.end }
    }

    func entries(in data: PetData) -> [DrinkEntry] {
        data.entries.filter { includes($0.date) }
            .sorted { $0.date < $1.date }
    }
}

struct PetData: Codable, Equatable {
    var version = 1
    var entries: [DrinkEntry] = []
    var restDays: Set<String> = []
    var checkIns: [String: CheckIn] = [:]
    var settings = Settings()
    var outfit = 0
    var room = 0
    var parties: [Party] = []
    var parkedParties: [Party] = []
    var lastWidgetAction: String?
    var recipes: [Drink] = []
    var lastID: String?
    var welcomed = false

    var activeParty: Party? {
        guard let last = parties.last, last.end == nil else { return nil }
        return last
    }

    var menu: [Drink] {
        let custom = recipes.filter { !Catalog.ids.contains($0.id) }
        return custom + Catalog.drinks.map { base in
            if let edit = recipes.first(where: { $0.id == base.id }) { return edit }
            var drink = base
            drink.price = settings.unitPrice
            return drink
        }
    }

    var mostRecentID: String? {
        entries.reversed().max(by: { $0.date < $1.date })?.drink.id
    }

    var lastDrink: Drink {
        let items = menu
        let target = lastID ?? mostRecentID ?? Catalog.drinks[0].id
        return items.first(where: { $0.id == target }) ?? items.first(where: { $0.id == Catalog.drinks[0].id }) ?? items[0]
    }

    func entries(on day: Date, calendar: Calendar = Day.calendar) -> [DrinkEntry] {
        let start = Day.start(day, calendar: calendar)
        let end = Day.add(1, to: start, calendar: calendar)
        return entries.filter { $0.date >= start && $0.date < end }.sorted { $0.date < $1.date }
    }

    func grams(on day: Date, calendar: Calendar = Day.calendar) -> Double {
        entries(on: day, calendar: calendar).reduce(0) { $0 + $1.grams }
    }

    func mood(on day: Date, calendar: Calendar = Day.calendar) -> PetMood {
        let previous = Day.add(-1, to: Day.start(day, calendar: calendar), calendar: calendar)
        return .resolve(grams: grams(on: day, calendar: calendar), previous: grams(on: previous, calendar: calendar),
                        rest: restDays.contains(Day.key(day, calendar: calendar)))
    }

    func streak(on day: Date, calendar: Calendar = Day.calendar) -> Int {
        var cursor = Day.start(day, calendar: calendar)
        if entries(on: day, calendar: calendar).isEmpty && !restDays.contains(Day.key(cursor, calendar: calendar)) {
            cursor = Day.add(-1, to: cursor, calendar: calendar)
        }
        var count = 0
        while count < restDays.count && restDays.contains(Day.key(cursor, calendar: calendar)) {
            count += 1
            cursor = Day.add(-1, to: cursor, calendar: calendar)
        }
        return count
    }

    func stage(pro: Bool) -> Int { Growth.stage(days: restDays.count, pro: pro) }

    func visibleOutfit(pro: Bool) -> Int {
        pro && Growth.available(outfit, in: Growth.outfits, days: restDays.count) ? outfit : 0
    }

    func visibleRoom(pro: Bool) -> Int {
        pro && Growth.available(room, in: Growth.rooms, days: restDays.count) ? room : 0
    }

    mutating func setRest(_ rest: Bool, on day: Date, through cutoff: Date = .distantFuture,
                          calendar: Calendar = Day.calendar) {
        let key = Day.key(day, calendar: calendar)
        if rest {
            if !entries(on: day, calendar: calendar).contains(where: { $0.date <= cutoff }) { restDays.insert(key) }
        } else { restDays.remove(key) }
    }

    @discardableResult
    mutating func log(_ drink: Drink, at date: Date, calendar: Calendar = Day.calendar) -> DrinkEntry {
        let entry = DrinkEntry(date: date, drink: drink, recordedDay: Day.key(date, calendar: calendar))
        entries.append(entry)
        lastID = mostRecentID
        restDays.remove(Day.key(date, calendar: calendar))
        welcomed = true
        return entry
    }

    mutating func replace(_ entry: DrinkEntry, calendar: Calendar = Day.calendar) {
        guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
        var edited = entry
        if entries[index].date != entry.date {
            edited.recordedDay = Day.key(entry.date, calendar: calendar)
            restDays.remove(edited.recordedDay)
        } else {
            edited.recordedDay = entries[index].recordedDay
        }
        entries[index] = edited
        lastID = mostRecentID
    }

    mutating func delete(_ id: UUID) {
        entries.removeAll { $0.id == id }
        lastID = mostRecentID
    }
}
