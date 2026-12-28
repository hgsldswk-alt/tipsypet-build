import SwiftUI
import WidgetKit
import StoreKit
import UIKit

enum Sheet: Identifiable {
    case pick, add(Date), edit(DrinkEntry), party, checkIn(String, CheckIn?), diary, paywall

    var id: String {
        switch self {
        case .pick: return "pick"
        case .add: return "add"
        case .edit: return "edit"
        case .party: return "party"
        case .checkIn: return "checkIn"
        case .diary: return "diary"
        case .paywall: return "paywall"
        }
    }
}

@MainActor
final class PetStore: ObservableObject {
    private(set) var rawData = PetData()
    @Published private(set) var data = PetData()
    @Published private(set) var now = Date()
    @Published var screen: Sheet?
    @Published var tab = 0
    @Published var calendarTarget: String?
    private var pendingRoute: URL?
    var editingGoals = false
    @Published var isPro = false
    @Published var product: Product?
    @Published var purchasing = false
    @Published var purchaseMessage: String?
    @Published var pendingApproval = false
    @Published var verifiedPro = false
    var entitlementRetry: Task<Void, Never>?
    var entitlementRequest = UUID()
    @Published var message: String?
    @Published var inlineError: String?
    @Published var reaction = 0
    @Published var levelUp = 0
    @Published var welcome = false
    @Published private(set) var failedRead = false
    @Published private var undoItem: Change?
    let demo: String?
    private var backupKey = ""

    private struct Change {
        let before: PetData
        let after: PetData
    }

    var instant: Date { demo == nil ? Date() : now }
    var canUndo: Bool { undoItem != nil }
    var canUndoDrinkChange: Bool {
        guard let undoItem else { return false }
        return undoItem.before.entries != undoItem.after.entries
    }
    var pausedParties: [Party] { (data.parties + data.parkedParties).filter(\.paused) }
    var partyUndo: DrinkEntry? {
        guard let party = data.activeParty, let item = undoItem, item.after.activeParty?.id == party.id,
              item.after.entries.count == item.before.entries.count + 1,
              let entry = item.after.entries.last, party.includes(entry.date) else { return nil }
        return entry
    }
    var scheme: ColorScheme? {
        switch data.settings.appearance {
        case 1: return .light
        case 2: return .dark
        default: return nil
        }
    }

    init(arguments: [String] = ProcessInfo.processInfo.arguments) {
        if let i = arguments.firstIndex(of: "-demo"), arguments.indices.contains(i + 1) {
            let state = arguments[i + 1]
            demo = state
            now = Demo.date
            install(Demo.make(state), at: now)
            isPro = state != "paywall"
            verifiedPro = isPro
            welcome = state == "welcome"
            tab = ["calendar": 1, "stats": 2, "collection": 3][state] ?? 0
        } else {
            demo = nil
            isPro = AccessCache.unlocked
            do {
                install(try Disk.read(), at: now)
                welcome = !UserDefaults.standard.bool(forKey: "seenPet") && !data.welcomed
                    && data.entries.isEmpty && data.restDays.isEmpty
            } catch { reportReadError(error) }
        }
    }

    private func install(_ original: PetData, at time: Date) {
        rawData = original
        now = time
        data = original.current(at: time)
    }

    func present(_ page: Sheet) {
        if case .party = page, !isPro && data.activeParty == nil && pausedParties.isEmpty { screen = .paywall }
        else { screen = page }
    }

    func open(_ url: URL) {
        guard demo == nil, url.scheme == "tipsypet" else { return }
        guard screen == nil, !editingGoals else { pendingRoute = url; return }
        reload()
        switch url.host {
        case "party": present(.party)
        case "calendar":
            guard let key = Reminders.calendarKey(for: url, at: now) else { return }
            calendarTarget = key
            tab = 1
        case "unlock": if !isPro { present(.paywall) }
        case "home": tab = 0
        default: break
        }
    }

    func resumeRoute() {
        guard let route = pendingRoute, screen == nil, !editingGoals else { return }
        pendingRoute = nil
        open(route)
    }

    func partyPickerClosed() {
        guard let route = pendingRoute else { return }
        if route.host == "party" { pendingRoute = nil }
        else { screen = nil }
    }

    func showWidgetFeedback() {
        guard demo == nil, WidgetFeedback.missed, message == nil, screen == nil else { return }
        message = L("未记录，请核对后重试")
        WidgetFeedback.missed = false
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func reportReadError(_ error: Error) {
        failedRead = true
        message = error.localizedDescription
    }

    func reload() {
        guard demo == nil else { return }
        now = Date()
        do {
            let fresh = try Disk.read()
            if fresh != rawData {
                undoItem = nil
                welcome = false
            }
            install(fresh, at: now)
            failedRead = false
        } catch {
            reportReadError(error)
            return
        }
        if backupKey != Day.key(now) {
            do {
                try Disk.shared().snapshot(now: now)
                backupKey = Day.key(now)
            } catch { message = error.localizedDescription }
        }
        sync()
    }

    func tick() {
        guard demo == nil else { return }
        let current = Date()
        if Day.key(current) != Day.key(now) || current < now {
            welcome = false
            reload()
        } else if rawData.entries.count != data.entries.count || !data.parkedParties.isEmpty {
            let visible = rawData.current(at: current)
            now = current
            if visible != data { data = visible; sync() }
        } else { now = current }
    }

    private func sync() {
        guard demo == nil else { return }
        WidgetCenter.shared.reloadAllTimelines()
        PartyBridge.sync(rawData)
        let snapshot = rawData
        Task { await Reminders.refresh(snapshot) }
    }

    @discardableResult
    func mutate(inline: Bool = false, _ change: (inout PetData) throws -> Void) -> Bool {
        let time = instant
        if inline { inlineError = nil }
        var prior = rawData
        do {
            let updated: PetData
            if demo != nil {
                var copy = rawData
                copy.organizeParties(at: time)
                try change(&copy)
                try copy.validate()
                updated = copy
            } else {
                updated = try Disk.update { current in
                    prior = current
                    current.organizeParties(at: time)
                    try change(&current)
                }
            }
            failedRead = false
            install(updated, at: time)
            if prior.activeParty?.id != updated.activeParty?.id { undoItem = nil }
            if prior.entries != updated.entries || prior.restDays != updated.restDays {
                welcome = false
                undoItem = Change(before: prior, after: updated)
                if data.stage(pro: isPro) > prior.current(at: time).stage(pro: isPro) { levelUp += 1 }
            }
            sync()
            return true
        } catch {
            if inline { inlineError = error.localizedDescription }
            else { message = error.localizedDescription }
            return false
        }
    }

    func logLast() { _ = record(data.lastDrink, at: instant) }

    @discardableResult
    func record(_ drink: Drink, at date: Date, replacing old: DrinkEntry? = nil, inline: Bool = false) -> Bool {
        let ok = mutate(inline: inline) { value in
            if let old {
                guard value.entries.contains(old) else { throw PetFailure.conflict }
                value.replace(DrinkEntry(id: old.id, date: date, drink: drink))
            } else {
                value.log(drink, at: date)
            }
        }
        if ok && old == nil && Day.key(date) == Day.key(now) {
            reaction = max(0, reaction) + 1
            if data.settings.haptics { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
        }
        return ok
    }

    @discardableResult
    func delete(_ entry: DrinkEntry, inline: Bool = false) -> Bool {
        mutate(inline: inline) { value in
            guard value.entries.contains(entry) else { throw PetFailure.missing }
            value.delete(entry.id)
        }
    }

    func setTodayRest(_ target: Bool, key: String) {
        guard Day.key(instant) == key else {
            reload()
            message = L("已换日，请核对今天的记录后再操作。")
            return
        }
        let ok = mutate { value in
            let date = instant
            guard Day.key(date) == key, value.restDays.contains(key) != target,
                  value.current(at: date).entries(on: date).isEmpty else { throw PetFailure.conflict }
            value.setRest(target, on: date, through: date)
        }
        if !ok && Day.key(instant) != key { reload() }
        if ok && data.settings.haptics { UISelectionFeedbackGenerator().selectionChanged() }
    }

    func undo(in partyID: UUID? = nil) {
        guard let item = undoItem else { return }
        let ok = mutate { value in
            if let partyID {
                guard let party = value.activeParty, party.id == partyID, let entry = partyUndo,
                      party.includes(entry.date) else { throw PetFailure.conflict }
            }
            guard value.entries == item.after.entries, value.restDays == item.after.restDays else {
                throw PetFailure.conflict
            }
            value.entries = item.before.entries
            value.restDays = item.before.restDays
            value.lastID = item.before.lastID
        }
        if ok { undoItem = nil }
    }

    func restore(_ value: PetData, expected: Disk.Original, merge: Bool) throws {
        let time = instant
        var prepared = value
        if !merge { prepared.prepareRestore(at: time) }
        if demo == nil { prepared = try Disk.shared().restore(prepared, expected: expected, now: time) }
        else { try prepared.validate() }
        install(prepared, at: time)
        failedRead = false
        welcome = false
        undoItem = nil
        sync()
    }
}
