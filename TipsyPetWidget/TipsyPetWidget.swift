import AppIntents
import SwiftUI
import WidgetKit

private struct WidgetPrivacy: ViewModifier {
    @Environment(\.redactionReasons) private var redaction

    @ViewBuilder func body(content: Content) -> some View {
        if redaction.contains(.privacy) {
            Image(systemName: "lock.fill")
                .accessibilityLabel(L("内容已隐藏"))
                .unredacted()
        } else {
            content
        }
    }
}

extension View {
    func protectedWidget() -> some View {
        modifier(WidgetPrivacy()).privacySensitive()
    }
}

private struct PetEntry: TimelineEntry {
    let date: Date
    let version: String
    let drink: Drink
    let stage: Int
    let outfit: Int
    let room: Int
    let pro: Bool
    let unavailable: Bool
    let missed: Bool
    let cups: Int
    let grams: Double
    let mood: PetMood

    init(date: Date, data source: PetData, pro: Bool, unavailable: Bool = false, missed: Bool = false) {
        let data = source.current(at: date)
        self.date = date
        version = PetLogIntent.versionForDisplay(data, at: date)
        drink = data.lastDrink
        stage = data.stage(pro: pro)
        outfit = data.visibleOutfit(pro: pro)
        room = data.visibleRoom(pro: pro)
        self.pro = pro
        self.unavailable = unavailable
        self.missed = missed
        let entries = data.entries(on: date)
        cups = entries.count
        grams = entries.reduce(0) { $0 + $1.grams }
        mood = data.mood(on: date)
    }
}

private struct PetProvider: TimelineProvider {
    func placeholder(in context: Context) -> PetEntry {
        var data = PetData()
        let now = Date()
        let drink = data.lastDrink
        _ = data.log(drink, at: now)
        return PetEntry(date: now, data: data, pro: true)
    }

    private func current(_ saved: PetData?) -> PetEntry {
        guard let saved else {
            return PetEntry(date: Date(), data: PetData(), pro: false, unavailable: true)
        }
        return PetEntry(date: Date(), data: saved, pro: AccessCache.unlocked, missed: WidgetFeedback.missed)
    }

    func getSnapshot(in context: Context, completion: @escaping (PetEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : current(try? Disk.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PetEntry>) -> Void) {
        let source = try? Disk.read()
        let entry = current(source)
        guard let source else {
            completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(900))))
            return
        }
        let boundary = Day.add(1, to: Day.start(entry.date))
        let nextDate = source.entries.lazy.map(\.date).filter { $0 > entry.date }.reduce(boundary, min)
        let next = PetEntry(date: nextDate, data: source, pro: entry.pro, missed: entry.missed)
        completion(Timeline(entries: [entry, next], policy: .after(nextDate)))
    }
}

private struct PetWidgetView: View {
    let entry: PetEntry
    @Environment(\.widgetFamily) private var family

    private var locked: Bool { !entry.unavailable && family != .systemSmall && !entry.pro }
    private var cupLabel: String { L("已记 %@", cupsText(entry.cups)) }
    private var empty: Bool { entry.cups == 0 && entry.mood != .rest }
    private var status: String { empty ? L("今天暂无记录") : entry.mood.title }
    private var record: String {
        if entry.cups > 0 { return cupLabel }
        return empty ? L("今天暂无记录") : L("已标记休肝日")
    }
    private var missedLabel: String { L("未记录，请核对后重试") }
    private var gramLabel: String { L("%.1f 克", entry.grams) }
    private var serving: String { entry.drink.title }
    private var action: PetLogIntent {
        PetLogIntent(version: entry.version, small: family == .systemSmall)
    }

    var body: some View {
        Group {
            if entry.missed && (family == .accessoryCircular || locked) {
                VStack(spacing: 0) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(family == .accessoryCircular ? L("未记上") : missedLabel)
                        .font(.caption2.bold()).lineLimit(2).multilineTextAlignment(.center)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(missedLabel)
            } else if entry.unavailable || locked {
                VStack(spacing: 3) {
                    Image(systemName: entry.unavailable ? "exclamationmark.triangle" : "lock.fill")
                    if family != .accessoryCircular {
                        Text(entry.unavailable ? L("请打开应用检查记录") : L("高级版")).font(.caption.bold())
                    }
                }
                .accessibilityLabel(entry.unavailable ? L("请打开应用检查记录") : L("高级版"))
            } else {
                content
            }
        }
        .minimumScaleFactor(0.65)
        .protectedWidget()
        .widgetURL(URL(string: locked && !entry.missed ? "tipsypet://unlock" : "tipsypet://home"))
        .containerBackground(for: .widget) { Color.cream }
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .systemSmall:
            VStack(spacing: 4) {
                reading.font(.caption.bold())
                petOrWarning
                logButton
            }
        case .systemMedium:
            HStack(spacing: 10) {
                petOrWarning.frame(maxWidth: 114)
                VStack(spacing: 7) {
                    reading.font(.subheadline.bold())
                    logButton
                    restButton
                }
            }
        case .accessoryCircular:
            Button(intent: action) {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        portrait.frame(width: 30, height: 30)
                        HStack(spacing: 2) {
                            Image(systemName: "plus.circle.fill").widgetAccentable()
                            Text(verbatim: String(entry.cups))
                        }
                        .font(.caption.bold()).lineLimit(1)
                    }
                }
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("记一杯 · %@", serving))
            .accessibilityValue(record)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                if entry.missed {
                    Text(missedLabel).font(.caption.bold()).lineLimit(2).widgetAccentable()
                    Text(record + " · " + gramLabel).font(.caption)
                } else {
                    HStack(spacing: 4) {
                        portrait.frame(width: 36, height: 36)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(L("今日纯酒精")).font(.caption.bold()).widgetAccentable()
                            Text(gramLabel).font(.title3.bold()).monospacedDigit()
                            Text(record).font(.caption)
                        }
                    }
                }
            }
            .lineLimit(1)
        default:
            EmptyView()
        }
    }

    private var portrait: some View {
        PetArt(mood: entry.mood, stage: entry.stage, outfit: entry.outfit,
               cups: entry.cups, animated: false)
    }

    @ViewBuilder private var petOrWarning: some View {
        if entry.missed {
            Text(missedLabel).font(.caption.bold()).foregroundStyle(Color.wineAccent)
                .multilineTextAlignment(.center).lineLimit(3)
        } else {
            PetRoom(theme: entry.room)
                .overlay { portrait.padding(.bottom, family == .systemMedium ? 16 : 0) }
                .overlay(alignment: .bottom) {
                    if family == .systemMedium {
                        Text(status).font(.caption.bold()).lineLimit(1)
                            .foregroundStyle(Color.candlelight)
                            .padding(.horizontal, 5).padding(.bottom, 5).padding(.top, 10)
                            .frame(maxWidth: .infinity)
                            .background(LinearGradient(colors: [.clear, .black.opacity(0.8)],
                                                       startPoint: .top, endPoint: .bottom))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(status)
                .accessibilityHidden(family == .systemSmall && empty)
        }
    }

    private var reading: some View {
        HStack(spacing: 4) {
            Text(family == .systemSmall ? record : cupLabel)
                .lineLimit(family == .systemSmall && entry.cups == 0 ? 2 : 1)
            Spacer(minLength: 0)
            Text(gramLabel).foregroundStyle(.secondary).layoutPriority(1)
        }
        .lineLimit(1).monospacedDigit()
        .foregroundStyle(Color.cocoa)
        .padding(.horizontal, 6).padding(.vertical, 3)
        .background(Color.paper, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var logButton: some View {
        Button(intent: action) {
            HStack(spacing: 5) {
                Image(systemName: "plus")
                Text(serving).lineLimit(1)
            }
            .font(.caption.bold()).foregroundStyle(.white)
            .padding(.horizontal, 7).frame(maxWidth: .infinity, minHeight: 33)
            .background(Color.wineButton, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("记一杯 · %@", serving))
    }

    @ViewBuilder private var restButton: some View {
        if entry.cups > 0 {
            Label(L("有饮酒记录，不能盖章"), systemImage: "leaf")
                .lineLimit(1).font(.caption).foregroundStyle(.secondary)
                .frame(minHeight: 33)
        } else if entry.mood == .rest {
            Label(L("已标记休肝日"), systemImage: "checkmark.circle.fill")
                .font(.caption.bold()).lineLimit(1).frame(minHeight: 33)
        } else {
            Button(intent: PetLogIntent(version: entry.version, small: false, rest: true)) {
                Label(L("今天休肝"), systemImage: "leaf.fill").lineLimit(1)
                    .font(.caption.bold()).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 33)
                    .background(Color.mistBlue, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}

struct TipsyPetWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TipsyPet", provider: PetProvider()) { entry in
            PetWidgetView(entry: entry)
        }
        .configurationDisplayName(Text(L("微醺小兽")))
        .description(Text(L("一键记下上一种酒，查看今日状态或标记休肝日。")))
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

@main
struct TipsyPetWidgets: WidgetBundle {
    var body: some Widget {
        TipsyPetWidget()
        PartyLiveWidget()
    }
}
