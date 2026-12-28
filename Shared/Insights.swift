import Foundation

enum ReviewPeriod: Hashable, CaseIterable {
    case week, month, year

    var title: String {
        switch self {
        case .week: return L("周")
        case .month: return L("月")
        case .year: return L("年")
        }
    }

    var component: Calendar.Component {
        switch self {
        case .week: return .weekOfYear
        case .month: return .month
        case .year: return .year
        }
    }

    func range(at date: Date, calendar: Calendar = Day.calendar) -> DateInterval {
        let logical = Day.start(date, calendar: calendar)
        guard let interval = calendar.dateInterval(of: component, for: logical) else {
            return DateInterval(start: logical, duration: 0)
        }
        func boundary(_ date: Date) -> Date {
            calendar.date(bySettingHour: 4, minute: 0, second: 0, of: date) ?? date
        }
        return DateInterval(start: boundary(interval.start), end: boundary(interval.end))
    }

    func label(_ range: DateInterval, calendar: Calendar = Day.calendar) -> String {
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
        switch self {
        case .week:
            let end = Day.add(-1, to: range.end, calendar: calendar)
            let sameYear = calendar.isDate(range.start, equalTo: end, toGranularity: .year)
            let short = style.month(.abbreviated).day()
            return range.start.formatted(short.year()) + " – " + end.formatted(sameYear ? short : short.year())
        case .month: return range.start.formatted(style.year().month(.wide))
        case .year: return range.start.formatted(style.year())
        }
    }
}

struct Insights {
    private struct Totals {
        var cups = 0
        var grams = 0.0

        mutating func add(_ entry: DrinkEntry) {
            cups += 1
            grams += entry.grams
        }
    }

    struct Point: Identifiable {
        let id: Date
        let cups: Int
        let grams: Double
        let restCount: Int
        let future: Bool
    }

    struct Mix: Identifiable {
        let id: String
        let count: Int
    }

    let range: DateInterval
    let points: [Point]
    let cups: Int
    let grams: Double
    let restCount: Int
    let spending: Double
    let savings: Double
    let savedEnergy: Double?
    let mix: [Mix]
    let weekdays: [Int]
    let overLimit: Int
    let coveredDays: Int
    let drinkDays: Int
    let highest: Double
    let parties: Int
    let partiesOverLimit: Int
    var isEmpty: Bool { cups == 0 && restCount == 0 && parties == 0 }

    var energy: Double { grams * 7 }
    var restsPerWeek: Double { Double(restCount) * 7 / Double(max(1, coveredDays)) }
    var mostCommonWeekdays: [Int] {
        guard let top = weekdays.max(), top > 0 else { return [] }
        return weekdays.indices.filter { weekdays[$0] == top }
    }

    init(data: PetData, period: ReviewPeriod, focus: Date, now: Date, calendar: Calendar = Day.calendar) {
        let range = period.range(at: focus, calendar: calendar)
        let today = Day.start(now, calendar: calendar)
        self.range = range
        var byDay = [Date: Totals]()
        var byName = [String: Int]()
        var total = 0.0, cost = 0.0, historical = 0.0
        var count = 0, historicalCount = 0

        for entry in data.entries where entry.date < range.end && entry.date <= now {
            historical += entry.grams
            historicalCount += 1
            guard entry.date >= range.start else { continue }
            let day = Day.start(entry.date, calendar: calendar)
            byDay[day, default: Totals()].add(entry)
            byName[entry.drink.title, default: 0] += 1
            count += 1
            total += entry.grams
            cost += entry.drink.price
        }

        var days = [Point]()
        var frequency = Array(repeating: 0, count: 7)
        var rest = 0, excess = 0, elapsed = 0
        var peak = 0.0
        var day = range.start
        while day < range.end {
            let totals = byDay[day] ?? Totals()
            let stamped = day <= today && totals.cups == 0 && data.restDays.contains(Day.key(day, calendar: calendar))
            if day <= today { elapsed += 1 }
            if stamped { rest += 1 }
            if totals.cups > 0 {
                frequency[calendar.component(.weekday, from: day) - 1] += 1
                if GramThreshold.exceeded(totals.grams, data.settings.limit) { excess += 1 }
                peak = max(peak, totals.grams)
            }
            days.append(Point(id: day, cups: totals.cups, grams: totals.grams,
                              restCount: stamped ? 1 : 0, future: day > today))
            let next = Day.add(1, to: day, calendar: calendar)
            guard next > day else { break }
            day = next
        }

        if period == .year {
            let months = Dictionary(grouping: days) { calendar.component(.month, from: $0.id) }
            points = months.keys.sorted().compactMap { key in
                guard let rows = months[key], let first = rows.first else { return nil }
                return Point(id: first.id, cups: rows.reduce(0) { $0 + $1.cups },
                             grams: rows.reduce(0.0) { $0 + $1.grams },
                             restCount: rows.reduce(0) { $0 + $1.restCount },
                             future: first.future)
            }
        } else {
            points = days
        }
        cups = count
        grams = total
        spending = cost
        restCount = rest
        savings = Double(rest) * data.settings.unitPrice
        savedEnergy = historicalCount > 0 ? Double(rest) * historical / Double(historicalCount) * 7 : nil
        weekdays = frequency
        coveredDays = elapsed
        overLimit = excess
        drinkDays = byDay.count
        highest = peak
        let gatherings = data.parties.filter { $0.start >= range.start && $0.start < range.end && !$0.isFuture(at: now) }
        parties = gatherings.count
        partiesOverLimit = Self.overLimitCount(gatherings, entries: data.entries, now: now, limit: data.settings.limit)
        mix = byName.map { Mix(id: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                lhs.count == rhs.count ? lhs.id < rhs.id : lhs.count > rhs.count
            }
    }

    private static func overLimitCount(_ parties: [Party], entries: [DrinkEntry], now: Date, limit: Double) -> Int {
        guard let first = parties.first, let last = parties.last else { return 0 }
        let cutoff = min(last.end ?? now, now)
        let sorted = entries.filter { $0.date >= first.start && $0.date <= cutoff }.sorted { $0.date < $1.date }
        var cursor = 0
        var count = 0
        for party in parties {
            while cursor < sorted.count && sorted[cursor].date < party.start { cursor += 1 }
            var index = cursor
            var grams = 0.0
            while index < sorted.count && sorted[index].date <= (party.end ?? now) {
                if party.includes(sorted[index].date) { grams += sorted[index].grams }
                index += 1
            }
            if GramThreshold.exceeded(grams, limit) { count += 1 }
        }
        return count
    }
}
