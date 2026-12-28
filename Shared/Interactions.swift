import AppIntents
import CryptoKit
import Foundation
import WidgetKit

enum AccessCache {
    private static let defaults = UserDefaults(suiteName: Disk.group)

    static var unlocked: Bool {
        get { defaults?.bool(forKey: "tipsyPet.unlocked") ?? false }
        set { defaults?.set(newValue, forKey: "tipsyPet.unlocked") }
    }
}

extension Notification.Name {
    static let petWidgetDidChange = Notification.Name("tipsyPet.widgetChanged")
}

enum WidgetFeedback {
    private static let defaults = UserDefaults(suiteName: Disk.group)
    static var missed: Bool {
        get { defaults?.bool(forKey: "tipsyPet.widgetMissed") ?? false }
        set { defaults?.set(newValue, forKey: "tipsyPet.widgetMissed") }
    }
}

struct PetLogIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "小组件快速记录"
    static var openAppWhenRun = false
    static var isDiscoverable: Bool { false }
    static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "记录版本") var version: String
    @Parameter(title: "按钮编号") var buttonID: String
    @Parameter(title: "标记休肝日") var rest: Bool
    @Parameter(title: "小号组件") var small: Bool

    init() {}

    init(data: PetData, now: Date, small: Bool, rest: Bool = false) {
        self.init(version: Self.token(data, at: now), small: small, rest: rest)
    }

    init(version: String, small: Bool, rest: Bool = false) {
        self.version = version
        self.buttonID = UUID().uuidString
        self.small = small
        self.rest = rest
    }

    static func token(_ source: PetData, at date: Date) -> String {
        versionForDisplay(source.current(at: date), at: date)
    }

    static func versionForDisplay(_ data: PetData, at date: Date) -> String {
        let day = Day.key(date)
        let entries = data.entries(on: date)
        let drink = data.lastDrink
        let mark = data.restDays.contains(day) ? "R" : "-"
        let grams = entries.reduce(0.0) { $0 + $1.grams }
        let fields = [day, mark, String(entries.count), String(grams), entries.last?.id.uuidString ?? "-",
                      drink.id, drink.name, String(drink.ml), String(drink.abv), String(drink.price)]
        let material = fields.map { "\($0.utf8.count):\($0)" }.joined()
        return Data(SHA256.hash(data: Data(material.utf8))).base64EncodedString()
    }

    enum Outcome: Equatable { case saved, duplicate, stale }

    static func apply(to data: inout PetData, at now: Date, version: String,
                      rest: Bool, small: Bool, pro: Bool, buttonID: String = "") -> Outcome {
        func receipt(_ result: String) -> String { "\(buttonID):\(version):\(rest):\(small):\(result)" }
        let visible = data.current(at: now)
        let current = versionForDisplay(visible, at: now)
        guard current == version else {
            return data.lastWidgetAction == receipt(current) ? .duplicate : .stale
        }
        guard small || pro else { return .stale }
        if rest {
            guard !small, visible.entries(on: now).isEmpty,
                  !visible.restDays.contains(Day.key(now)) else { return .stale }
            data.setRest(true, on: now, through: now)
        } else {
            data.log(visible.lastDrink, at: now)
        }
        data.lastWidgetAction = receipt(token(data, at: now))
        return .saved
    }

    func perform() async throws -> some IntentResult {
        guard !ProcessInfo.processInfo.arguments.contains("-demo") else { return .result() }
        defer { WidgetCenter.shared.reloadAllTimelines() }
        var outcome = Outcome.stale
        let saved: PetData
        do {
            saved = try Disk.update { data in
                outcome = Self.apply(to: &data, at: Date(), version: version, rest: rest,
                                     small: small, pro: AccessCache.unlocked, buttonID: buttonID)
            }
        } catch {
            WidgetFeedback.missed = true
            throw error
        }
        switch outcome {
        case .duplicate: return .result()
        case .stale: WidgetFeedback.missed = true
        case .saved: WidgetFeedback.missed = false
        }
        let didSave = outcome == .saved
        #if !WIDGET_EXTENSION
        await MainActor.run {
            NotificationCenter.default.post(name: .petWidgetDidChange, object: nil)
            if didSave { PartyBridge.sync(saved) }
        }
        if didSave { await PartyBridge.waitForUpdates() }
        #endif
        if didSave { await Reminders.refresh(saved) }
        return .result()
    }
}
