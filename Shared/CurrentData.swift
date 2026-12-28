import Foundation

extension PetData {
    func current(at now: Date, calendar: Calendar = Day.calendar) -> PetData {
        var value = self
        let today = Day.key(now, calendar: calendar)
        if entries.contains(where: { $0.date > now }) {
            value.entries = entries.filter { $0.date <= now }
            value.lastID = value.mostRecentID
        }
        value.restDays = restDays.filter { $0 <= today }
        if !value.restDays.isEmpty {
            for entry in value.entries {
                value.restDays.remove(Day.key(entry.date, calendar: calendar))
            }
        }
        value.checkIns = checkIns.filter { $0.key <= today }
        value.organizeParties(at: now)
        return value
    }

    func hasCheckInSource(_ key: String) -> Bool {
        entries.contains { $0.recordedDay == key }
    }

    mutating func saveCheckIn(_ item: CheckIn?, key: String, original: CheckIn?) throws {
        guard checkIns[key] == original else { throw PetFailure.conflict }
        guard original != nil || hasCheckInSource(key) else { throw PetFailure.missing }
        checkIns[key] = item
    }

    func futureSummary(at now: Date) -> String? {
        let today = Day.key(now)
        let future = entries.filter { $0.date > now }
        let days = restDays.filter { $0 > today }
        let notes = checkIns.keys.filter { $0 > today }
        let held = parkedParties + parties.filter { $0.isFuture(at: now) }
        var lines: [String] = []
        if !future.isEmpty || !days.isEmpty || !notes.isEmpty || !held.isEmpty {
            var keys = days.union(notes)
            for entry in future { keys.insert(Day.key(entry.date)) }
            for party in held {
                keys.insert(Day.key(max(party.end ?? party.start, party.lastWater ?? party.start)))
            }
            let dates = keys.sorted().prefix(5).joined(separator: " · ") + (keys.count > 5 ? " …" : "")
            lines.append(L("暂存数据：记录 %d、休肝章 %d、体感 %d、聚会 %d。涉及日期：%@",
                           future.count, days.count, notes.count, held.count, dates))
            lines.append(L("未来数据到时才计入，时间重叠的聚会继续暂存。"))
        }
        for party in (parties + parkedParties) where party.paused {
            lines.append(L("已暂停的聚会开始于 %@", party.start.formatted(date: .abbreviated, time: .shortened)))
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    mutating func organizeParties(at now: Date) {
        if parties.contains(where: { $0.isFuture(at: now) }) {
            parkedParties.append(contentsOf: parties.filter { $0.isFuture(at: now) })
            parties.removeAll { $0.isFuture(at: now) }
        }
        guard !parkedParties.isEmpty else { return }
        if parkedParties.contains(where: { $0.end == nil }) {
            let last = entries.lazy.filter { $0.date <= now }.map(\.date).max()
            parkedParties = parkedParties.map { $0.pausing(after: last, at: now) }
        }
        var held: [Party] = []
        for party in parkedParties {
            guard let end = party.end, !party.isFuture(at: now),
                  !parties.contains(where: { $0.start <= end && ($0.end ?? .distantFuture) >= party.start })
            else { held.append(party); continue }
            parties.append(party)
        }
        parties.sort { $0.start < $1.start }
        parkedParties = held
    }

    mutating func prepareRestore(at now: Date) {
        let last = entries.lazy.filter { $0.date <= now }.map(\.date).max()
        parties = parties.map { $0.pausing(after: last, at: now) }
        organizeParties(at: now)
        lastWidgetAction = nil
    }
}

private extension Party {
    func pausing(after last: Date?, at now: Date) -> Party {
        guard end == nil else { return self }
        var closed = self
        let stop = max(start, last ?? start, lastWater ?? start, pauses.last?.end ?? start)
        closed.end = stop
        closed.paused = true
        let gap = max(now, start, pauses.last?.end ?? start)
        if gap < stop { closed.pauses.append(DateInterval(start: gap, end: stop)) }
        return closed
    }
}
