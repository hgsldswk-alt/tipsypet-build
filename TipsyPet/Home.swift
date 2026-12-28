import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject private var store: PetStore
    @Environment(\.dynamicTypeSize) private var size
    @ScaledMetric(relativeTo: .callout) private var captionHeight: CGFloat = 20
    @State private var showGuide = false
    @State private var holding = false

    private var cups: [DrinkEntry] { store.data.entries(on: store.now) }
    private var grams: Double { cups.reduce(0) { $0 + $1.grams } }
    private var streak: Int { store.data.streak(on: store.now) }
    private var mood: PetMood { store.welcome ? .welcome : store.data.mood(on: store.now) }
    private var drink: Drink { store.data.lastDrink }
    private var yesterday: Date { Day.add(-1, to: Day.start(store.now)) }
    private var needsCheck: Bool {
        store.data.hasCheckInSource(Day.key(yesterday)) && store.data.checkIns[Day.key(yesterday)] == nil
    }

    var body: some View {
        GeometryReader { proxy in
            let width = min(660, proxy.size.width)
            let inset = max(14, width * 0.045)
            let gap: CGFloat = proxy.size.height < 630 ? 10 : min(20, max(12, width * 0.038))
            let roomWidth = max(0, width - 2 * inset)
            let height = min(roomWidth * 5 / 6, max(180, proxy.size.height - 336))
            ScrollView {
                VStack(spacing: gap) {
                    VStack(spacing: gap) {
                        header
                        counters
                        room(height: height)
                        if GramThreshold.reached(grams, store.data.settings.limit) {
                            limitNotice
                        }
                        actions
                        pickerRow
                        if cups.isEmpty && store.canUndoDrinkChange {
                            undoButton.buttonStyle(.plain).foregroundStyle(Color.blueInk)
                        }
                        Text(L("酒后勿驾车，未成年人禁止饮酒。"))
                            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .padding(.top, gap * 1.3).padding(.bottom, gap)
                    .frame(minHeight: min(proxy.size.height, 800), alignment: .top)
                    if needsCheck { checkIn }
                    growth
                    guide
                    if !cups.isEmpty { logList }
                }
                .padding(.horizontal, inset).padding(.bottom, gap)
                .frame(maxWidth: width).frame(maxWidth: .infinity)
            }
        }
        .background(Color.cream.ignoresSafeArea())
        .sheet(isPresented: $showGuide) { WidgetGuide() }
        .task {
            if store.demo == nil && store.welcome {
                UserDefaults.standard.set(true, forKey: "seenPet")
                try? await Task.sleep(for: .seconds(6))
                if !Task.isCancelled { store.welcome = false }
            }
        }
    }

    private var header: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(alignment: .leading, spacing: 2) {
            Text(Day.start(store.now).formatted(.dateTime.month().day().weekday(.abbreviated)))
                .font(.subheadline.weight(.medium)).foregroundStyle(Color.warmGray)
            layout {
                Text(L("微醺小兽"))
                    .font(.largeTitle.bold()).foregroundStyle(Color.cocoa)
                    .lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.65)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                Button { store.present(.party) } label: {
                    Text(store.data.activeParty == nil ? L("聚会模式") : L("聚会中"))
                        .font(.callout.bold()).foregroundStyle(.white)
                        .lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.8)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Color.mistBlue, in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("party.open")
            }
        }
    }

    private var counters: some View {
        let amount = grams.formatted(.number.precision(.fractionLength(0...1)))
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            metric(L("今天"), cupsText(cups.count))
            separator
            metric(L("纯酒精"), L("%@ 克", amount))
            separator
            metric(L("连续休肝"), daysText(streak))
        }
        .padding(.vertical, 12).frame(minHeight: 74).petSurface()
    }

    @ViewBuilder private var separator: some View {
        if size.isAccessibilitySize {
            Divider().padding(.horizontal, 20)
        } else {
            Color.warmGray.opacity(0.35).frame(width: 0.75, height: 42)
        }
    }

    private func metric(_ name: String, _ value: String) -> some View {
        var reading = AttributedString(value)
        if let space = reading.characters.firstIndex(of: " ") {
            reading[..<space].font = Font.title2.bold().monospacedDigit()
        }
        return VStack(spacing: 3) {
            Text(name).font(.subheadline.weight(.medium)).foregroundStyle(Color.warmGray)
            Text(reading).font(.callout.bold()).foregroundStyle(Color.cocoa)
        }
        .padding(.horizontal, 4).frame(maxWidth: .infinity)
        .lineLimit(size.isAccessibilitySize ? nil : 1)
        .minimumScaleFactor(0.7).multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }

    private func room(height: CGFloat) -> some View {
        let side = height * 0.81
        let theme = store.data.visibleRoom(pro: store.isPro)
        let stage = store.data.stage(pro: store.isPro)
        let neck = PetAnchors.of(stage: stage, mood: mood).neck
        let shift = mood == .asleep ? 0 : min(20, max(-20, 100 - neck.x))
        let clearance = max(height * 0.065, captionHeight + 3 - side * 0.08 + height * 0.048)
        return VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                PetRoom(theme: theme)
                    .frame(height: theme == 0 ? height * 1.22 : height)
                    .frame(height: height, alignment: .bottom)
                pet(side: side, stage: stage)
                    .offset(x: side * shift / 200)
                    .padding(.bottom, size.isAccessibilitySize ? 0 : clearance)
                if !size.isAccessibilitySize {
                    LinearGradient(colors: [.clear, .black.opacity(0.62)], startPoint: .top, endPoint: .bottom)
                        .frame(height: height * 0.24)
                        .allowsHitTesting(false)
                    moodLabel
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .padding(.bottom, height * 0.048)
                }
            }
            .frame(maxWidth: .infinity).frame(height: height)
            if size.isAccessibilitySize {
                moodLabel.padding(.vertical, 12).background(Color.wineButton)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func pet(side: CGFloat, stage: Int) -> some View {
        Button {
            store.reaction = min(0, store.reaction) - 1
            if store.data.settings.haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        } label: {
            PetArt(mood: mood, stage: stage,
                   outfit: store.data.visibleOutfit(pro: store.isPro), cups: cups.count,
                   animated: store.demo == nil || ProcessInfo.processInfo.arguments.contains("-animate"),
                    reaction: store.reaction, levelUp: store.levelUp)
                .frame(width: side, height: side)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("摸摸小兽 · %@", mood.title))
        .accessibilityIdentifier("pet.touch")
    }

    private var moodLabel: some View {
        Text(caption)
            .font(.callout.bold()).foregroundStyle(Color.candlelight)
            .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12).frame(maxWidth: .infinity)
            .accessibilityIdentifier("pet.caption")
    }

    private var caption: String {
        if mood == .welcome { return L("今天有记录要补吗?") }
        if mood == .tipsy { return L("小兽脸红了，喝口水吧") }
        return mood.title
    }

    private var limitNotice: some View {
        VStack(spacing: 4) {
            Label(L("已到自定上限，先停下来休息吧。"), systemImage: "drop.fill")
                .font(.subheadline.bold()).foregroundStyle(Color.wineAccent)
            Text(store.data.settings.referenceLine).font(.caption).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
    }

    private var actions: some View {
        let stack = size.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 14))
        return stack {
            Button {
                if !holding { store.logLast() }
                holding = false
            } label: {
                Label(L("记一杯"), systemImage: "plus")
                    .lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.75)
                    .petButton()
            }
            .buttonStyle(.plain)
            .simultaneousGesture(LongPressGesture(minimumDuration: 0.45).onEnded { _ in
                holding = true
                store.present(.pick)
            })
            .onChange(of: store.screen?.id) { _, id in if id == nil { holding = false } }
            .accessibilityHint(L("按住可选酒种"))
            .accessibilityIdentifier("log.quick")
            Button {
                store.calendarTarget = Day.key(store.now)
                store.tab = 1
            } label: {
                Text(L("今日明细"))
                    .lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.75)
                    .petButton(.mistBlue)
            }
            .accessibilityIdentifier("today.details")
        }.buttonStyle(.plain)
    }

    private var pickerRow: some View {
        let layout = size.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 4))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            Button { store.present(.pick) } label: {
                HStack(spacing: 14) {
                    Image(systemName: drink.icon).font(.title2)
                        .foregroundStyle(Color.amber).accessibilityHidden(true)
                    serving
                }
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityHint(L("选酒种或补记"))
            .accessibilityIdentifier("pick.open")
            if cups.isEmpty || store.canUndo {
                rowAction
                    .font(.subheadline.bold()).foregroundStyle(Color.blueInk)
                    .lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.8)
                    .layoutPriority(1)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, size.isAccessibilitySize ? 12 : 0)
        .buttonStyle(.plain).petSurface(radius: 17)
    }

    private var serving: some View {
        ViewThatFits(in: .horizontal) {
            Text(drink.title + " · " + drink.measure)
                .font(.callout.bold()).fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: 2) {
                Text(drink.title).font(.subheadline.bold())
                Text(drink.measure).font(.footnote)
            }
            .padding(.vertical, 8)
        }
        .foregroundStyle(Color.cocoa)
        .multilineTextAlignment(.leading)
    }

    @ViewBuilder private var rowAction: some View {
        if cups.isEmpty {
            let key = Day.key(store.now)
            let target = !store.data.restDays.contains(key)
            Button { store.setTodayRest(target, key: key) } label: {
                Text(target ? L("今天休肝") : L("取消休肝"))
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
            .accessibilityIdentifier("rest.toggle")
        } else if store.canUndo {
            undoButton
        }
    }

    private var undoButton: some View {
        Button { store.undo() } label: {
            Label(L("撤销"), systemImage: "arrow.uturn.backward")
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier("log.undo")
    }

    private var growth: some View {
        Button { store.tab = 3 } label: {
            HStack {
                Label(L("成长图鉴"), systemImage: "pawprint.fill").font(.subheadline.bold())
                Spacer()
                Text(Growth.stageNames[store.data.stage(pro: store.isPro) - 1])
                    .font(.subheadline).foregroundStyle(Color.blueInk)
                Image(systemName: "chevron.right").font(.caption.bold())
            }.foregroundStyle(Color.cocoa).petCard()
        }.buttonStyle(.plain)
    }

    private var checkIn: some View {
        let key = Day.key(yesterday)
        return Button { store.present(.checkIn(key, store.data.checkIns[key])) } label: {
            HStack {
                PetArt(mood: .hangover, stage: 2, outfit: 0, cups: 0, animated: false).frame(width: 50, height: 50)
                Text(L("今早感觉怎么样？")).font(.headline)
                Spacer()
                Image(systemName: "chevron.right")
            }.petCard()
        }.buttonStyle(.plain)
    }

    private var guide: some View {
        Button { showGuide = true } label: {
            HStack {
                Image(systemName: "lock.rectangle.stack.fill").font(.title2).foregroundStyle(Color.wineAccent)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("锁屏轻点，记一杯")).font(.subheadline.bold())
                    Text(L("本机记录 · 无广告 · 一次买断高级版")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold())
            }.petCard()
        }.buttonStyle(.plain)
    }

    private var logList: some View {
        VStack(spacing: 12) {
            ForEach(cups.reversed()) { entry in
                Button { store.present(.edit(entry)) } label: {
                    HStack {
                        Text(entry.date, style: .time).monospacedDigit().foregroundStyle(.secondary)
                        Text(entry.drink.title)
                        Spacer()
                        Text(L("%.1f 克", entry.grams))
                        Image(systemName: "pencil")
                    }
                    .font(.subheadline).frame(minHeight: 36).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.petCard()
    }
}

struct WidgetGuide: View {
    @EnvironmentObject private var store: PetStore
    @Environment(\.dismiss) private var dismiss
    @State private var unlock = false
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 14) {
                        RoomPortrait(theme: store.data.visibleRoom(pro: store.isPro), ratio: 1.1) {
                            PetArt(mood: store.data.mood(on: store.now), stage: store.data.stage(pro: store.isPro),
                                   outfit: store.data.visibleOutfit(pro: store.isPro),
                                   cups: store.data.entries(on: store.now).count, animated: false)
                        }
                        .frame(maxWidth: 110)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L("今日纯酒精")).font(.caption).foregroundStyle(Color.warmGray)
                            Text(L("%.1f 克", store.data.grams(on: store.now))).font(.title2.bold())
                            Label(store.data.lastDrink.title, systemImage: "plus")
                                .font(.caption.bold()).foregroundStyle(.white)
                                .padding(.vertical, 7).padding(.horizontal, 12)
                                .background(Color.wineButton, in: Capsule())
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.foregroundStyle(Color.cocoa).petCard()
                    Text(L("长按主屏幕，编辑并添加「微醺小兽」小组件。小号可免费记录上次的杯型。"))
                    Text(L("长按锁屏并自定，轻点小组件区域。圆形按钮记一杯，长条显示今天的纯酒精量。"))
                    Text(L("中号提供记录和休肝按钮。中号及锁屏组件需要高级版。系统可能要求先解锁。"))
                    if !store.isPro {
                        Button { unlock = true } label: { Text(L("查看高级版")).petButton() }
                    }
                }.padding().frame(maxWidth: 620)
            }.background(Color.cream).navigationTitle(L("小组件"))
                .toolbar { Button(L("关闭")) { dismiss() } }
        }.sheet(isPresented: $unlock) { PaywallView() }
    }
}
