import Foundation
import UserNotifications

enum Reminders {
    struct Notice {
        let date: Date
        let id: String
        let title: String
        let body: String
        let route: String
    }

    private static let prefix = "tipsypet.reminder."
    private static let coordinator = Coordinator()

    static func calendarKey(for url: URL, at now: Date) -> String? {
        guard url.scheme == "tipsypet", url.host == "calendar",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              items.count == 1, items[0].name == "day", let key = items[0].value,
              let day = Day.date(key), day <= Day.start(now) else { return nil }
        return key
    }

    static func plan(_ source: PetData, from now: Date, limit: Int = 64) -> [Notice] {
        let prefs = source.settings
        guard limit > 0, prefs.restReminder || prefs.morningReminder || prefs.waterReminder else { return [] }
        let data = source.current(at: now)
        let count = min(64, limit)
        var plan: [Notice] = []
        let calendar = Day.calendar
        let recorded = recordedDays(in: data)
        let today = calendar.startOfDay(for: now)

        func notice(date: Date, id: String, title: String, body: String, route: String) -> Notice {
            Notice(date: date, id: prefix + id,
                   title: prefs.detailedReminders ? title : L("有一条日记提醒"),
                   body: prefs.detailedReminders ? body : "", route: route)
        }

        if prefs.waterReminder, let due = waterDate(data), due > now {
            plan.append(notice(date: due, id: "water",
                               title: L("该喝点水了"), body: L("放慢节奏，休息一下吧。"),
                               route: data.activeParty == nil ? "tipsypet://home" : "tipsypet://party"))
        }

        if prefs.restReminder || prefs.morningReminder {
            for offset in 0...(count + 1) {
                let date = Day.add(offset, to: today)
                if prefs.restReminder,
                   let fire = calendar.date(bySettingHour: prefs.restHour, minute: prefs.restMinute,
                                            second: 0, of: date),
                   fire > now, !recorded.contains(Day.key(fire)) {
                    plan.append(notice(date: fire, id: "rest." + Day.key(fire),
                                       title: L("给自己一个休肝日"), body: L("今天不喝酒，让小兽也歇一歇。"),
                                       route: "tipsypet://home"))
                }
                if prefs.morningReminder,
                   let fire = calendar.date(bySettingHour: prefs.morningHour, minute: prefs.morningMinute,
                                            second: 0, of: date), fire > now {
                    let previous = Day.key(Day.add(-1, to: Day.start(fire)))
                    if !recorded.contains(previous) {
                        plan.append(notice(date: fire, id: "morning." + previous,
                                           title: L("昨天还没有记录"), body: L("可以补记昨天的情况，也可以标记休肝日。"),
                                           route: "tipsypet://calendar?day=" + previous))
                    }
                }
                if plan.count >= count && offset > 0 { break }
            }
        }
        return Array(plan.sorted { $0.date < $1.date }.prefix(count))
    }

    private static func waterDate(_ data: PetData) -> Date? {
        let minutes = data.settings.waterMinutes
        if let party = data.activeParty { return party.waterDue(minutes: minutes) }
        guard let last = data.entries.max(by: { $0.date < $1.date }),
              !data.parties.contains(where: { $0.includes(last.date) })
        else { return nil }
        return last.date.addingTimeInterval(Double(minutes) * 60)
    }

    private static func recordedDays(in data: PetData) -> Set<String> {
        let calendar = Day.calendar
        return data.restDays.union(data.entries.map { Day.key($0.date, calendar: calendar) })
    }

    static func triggerComponents(for notice: Notice) -> DateComponents {
        let fire = Date(timeIntervalSince1970: ceil(notice.date.timeIntervalSince1970))
        var calendar = Day.calendar
        let water = notice.id == prefix + "water"
        if water { calendar.timeZone = TimeZone(secondsFromGMT: 0)! }
        var components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fire)
        components.calendar = calendar
        if water { components.timeZone = calendar.timeZone }
        return components
    }

    static func shouldClearDelivered(id: String, title: String, body: String,
                                     prefs: Settings, recorded: Set<String>) -> Bool {
        guard id.hasPrefix(prefix) else { return false }
        if !prefs.detailedReminders && (title != L("有一条日记提醒") || !body.isEmpty) { return true }
        let kind = id.dropFirst(prefix.count)
        if kind == "water" { return !prefs.waterReminder }
        if kind.hasPrefix("rest.") {
            return !prefs.restReminder || recorded.contains(String(kind.dropFirst("rest.".count)))
        }
        if kind.hasPrefix("morning.") {
            return !prefs.morningReminder || recorded.contains(String(kind.dropFirst("morning.".count)))
        }
        return false
    }

    #if !WIDGET_EXTENSION
    static func request() async -> Bool {
        guard !ProcessInfo.processInfo.arguments.contains("-demo") else { return true }
        let center = UNUserNotificationCenter.current()
        if await center.notificationSettings().authorizationStatus == .notDetermined {
            return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        }
        return await allowed()
    }
    #endif

    static func allowed() async -> Bool {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional || status == .ephemeral
    }

    static func refresh(_ data: PetData) async {
        guard !ProcessInfo.processInfo.arguments.contains("-demo") else { return }
        await coordinator.applyLatest(data)
    }

    private actor Coordinator {
        private var pending: Task<Void, Never>?

        func applyLatest(_ data: PetData) async {
            let previous = pending
            let task = Task {
                await previous?.value
                let latest = (try? Disk.read()) ?? data
                await Reminders.reconcile(latest)
            }
            pending = task
            await task.value
        }
    }

    private static func reconcile(_ data: PetData) async {
        let center = UNUserNotificationCenter.current()
        let now = Date()
        let notices = await allowed() ? plan(data, from: now) : []
        let desired = Set(notices.map(\.id))
        let old = await center.pendingNotificationRequests()
        let existing = Dictionary(uniqueKeysWithValues: old.map { ($0.identifier, $0) })
        let obsolete = existing.keys.filter { $0.hasPrefix(prefix) && !desired.contains($0) }
        if !obsolete.isEmpty { center.removePendingNotificationRequests(withIdentifiers: obsolete) }
        let delivered = await center.deliveredNotifications()
        if !delivered.isEmpty {
            let recorded = recordedDays(in: data.current(at: now))
            let remove = delivered.map(\.request).filter { request in
                shouldClearDelivered(id: request.identifier, title: request.content.title, body: request.content.body,
                                     prefs: data.settings, recorded: recorded)
            }.map(\.identifier)
            if !remove.isEmpty { center.removeDeliveredNotifications(withIdentifiers: remove) }
        }
        for notice in notices {
            let fire = Date(timeIntervalSince1970: ceil(notice.date.timeIntervalSince1970))
            let components = triggerComponents(for: notice)
            if let previous = existing[notice.id], previous.content.title == notice.title,
               previous.content.body == notice.body, previous.content.userInfo["route"] as? String == notice.route,
               let trigger = previous.trigger as? UNCalendarNotificationTrigger,
               trigger.dateComponents.timeZone == components.timeZone, trigger.nextTriggerDate() == fire {
                continue
            }
            let content = UNMutableNotificationContent()
            content.title = notice.title
            content.body = notice.body
            content.sound = .default
            content.userInfo = ["route": notice.route]
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: notice.id, content: content, trigger: trigger))
        }
    }
}
