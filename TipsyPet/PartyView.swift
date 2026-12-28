import SwiftUI

@MainActor
struct PartyView: View {
    @EnvironmentObject private var store: PetStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @ObservedObject private var bridge = PartyBridge.shared
    @State private var choosing = false
    @State private var ending = false
    @State private var resuming: Party?
    @State private var selected: UUID?
    @State private var requesting = false
    @State private var denied = false

    private var now: Date { store.instant }
    private var prefs: Settings { store.data.settings }
    private var active: Party? { store.data.activeParty }
    private var past: [Party] { Array(store.data.parties.filter { $0.end != nil && !$0.paused }.reversed()) }
    private var summary: Party? { past.first(where: { $0.id == selected }) ?? past.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(store.pausedParties) { party in pausedCard(party) }
                    if let party = active {
                        if store.verifiedPro { live(party) }
                        else { Text(L("聚会开始于 %@", stamp(party.start))).petCard() }
                    } else if store.verifiedPro {
                        idle
                    } else if store.pausedParties.isEmpty {
                        Text(store.purchaseMessage ?? L("正在核验高级版…")).font(.subheadline)
                        Button(L("重试")) { Task { _ = await store.refreshEntitlements() } }
                    }
                    Text(L("酒后勿驾车，未成年人禁止饮酒。"))
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: 580).padding(18).frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("party.screen")
            .background(Color.cream.ignoresSafeArea())
            .navigationTitle(L("聚会模式")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(active == nil ? L("关闭") : L("收起")) { dismiss() }
                }
                if active != nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L("结束")) { ending = true }
                            .accessibilityIdentifier("party.end")
                    }
                }
            }
            .sheet(isPresented: $choosing, onDismiss: { store.partyPickerClosed() }) { DrinkPicker() }
            .alert(L("继续这场聚会？"), isPresented: Binding(
                get: { resuming != nil }, set: { if !$0 { resuming = nil } }
            ), presenting: resuming) { party in
                Button(L("取消"), role: .cancel) {}
                Button(L("继续聚会")) { resolve(party, resume: true) }
            } message: { party in
                Text(L("聚会开始于 %@。继续后将关联新记录，并尝试在锁屏显示实时活动。", stamp(party.start)))
            }
            .alert(L("结束这次聚会？"), isPresented: $ending) {
                Button(L("取消"), role: .cancel) {}
                Button(store.verifiedPro ? L("查看小结") : L("结束聚会并保留记录")) { finish() }
            } message: {
                Text(L("已有记录会保留，锁屏实时活动和聚会喝水提醒将结束。"))
            }
            .task(id: phase) {
                if phase == .active, store.demo == nil, prefs.waterReminder, store.verifiedPro {
                    denied = !(await Reminders.allowed())
                }
            }
        }
        .tint(Color.wineAccent)
    }

    private func pausedCard(_ party: Party) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("已暂停的聚会开始于 %@", stamp(party.start))).font(.headline)
            Text(L("已有记录会保留，暂停期间的记录不会加入这场聚会。")).font(.footnote)
            if store.verifiedPro && store.data.parties.last?.id == party.id {
                Button(L("继续聚会")) { resuming = party }
            }
            Button(L("结束聚会并保留记录")) { resolve(party, resume: false) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).petCard()
    }

    private func resolve(_ party: Party, resume: Bool) {
        let date = now
        let verified = store.verifiedPro
        let saved = store.mutate { data in
            try data.resolvePause(party.id, resume: resume, pro: verified, at: date)
        }
        if saved && !verified && active == nil && store.pausedParties.isEmpty { dismiss() }
    }

    @ViewBuilder private func live(_ party: Party) -> some View {
        let entries = party.entries(in: store.data)
        let state = party.activityState(in: store.data)
        TimelineView(.periodic(from: .now, by: 15)) { tick in
            let date = store.demo == nil ? tick.date : store.now
            VStack(spacing: 14) {
                overview(party, state: state, entries: entries, date: date)
                waterCard(party, due: state.nextWater, date: date)
            }
        }
        logControls
        if let problem = bridge.problem, store.demo == nil {
            HStack {
                Text(problem).font(.footnote)
                Spacer(minLength: 6)
                Button(L("重试")) { PartyBridge.sync(store.data, retry: true) }
            }
            .petCard()
        }
        events(entries, start: party.start)
        preferences
    }

    @ViewBuilder private var idle: some View {
        if let summary {
            let entries = summary.entries(in: store.data)
            HStack {
                Text(L("聚会小结")).font(.title3.bold()).foregroundStyle(Color.cocoa)
                Spacer()
                Menu {
                    ForEach(past) { party in
                        Button(stamp(party.start)) { selected = party.id }
                    }
                } label: {
                    Label(stamp(summary.start), systemImage: "chevron.down.circle")
                        .font(.subheadline.bold())
                }
                .disabled(past.count <= 1)
            }
            overview(summary, state: summary.activityState(in: store.data),
                     entries: entries, date: summary.end ?? now)
            if let water = summary.lastWater {
                Label(L("上次喝水 %@", clock(water)), systemImage: "drop.fill")
                    .font(.subheadline).foregroundStyle(Color.blueInk)
            }
            startButton
            events(entries, start: summary.start)
            preferences
        } else {
            VStack(spacing: 12) {
                PetArt(mood: store.data.mood(on: store.now), stage: store.data.stage(pro: store.isPro),
                       outfit: store.data.visibleOutfit(pro: store.isPro), cups: store.data.entries(on: store.now).count,
                       animated: store.demo == nil)
                    .frame(height: 170)
                Text(L("聊聊天，也记得喝水")).font(.title2.bold()).foregroundStyle(Color.cocoa)
                Text(L("从开始到结束，每杯都记下时间。锁屏上能看到杯数和下次喝水时间。"))
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity).petCard()
            preferences
            startButton
        }
    }

    private var startButton: some View {
        Button {
            guard store.verifiedPro else { return }
            let date = now
            store.mutate { try $0.beginParty(at: date) }
        } label: {
            Label(L("开始聚会"), systemImage: "moon.stars.fill").petButton(.mistBlue)
        }
        .buttonStyle(.plain).disabled(!store.verifiedPro || store.data.parties.contains(where: { $0.paused }))
        .accessibilityIdentifier("party.start")
    }

    private func overview(_ party: Party, state: PartyAttributes.ContentState,
                          entries: [DrinkEntry], date: Date) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 12))
        let mood = PetMood.resolve(grams: state.grams, previous: 0, rest: false)
        return VStack(spacing: 12) {
            layout {
                PetArt(mood: mood, stage: store.data.stage(pro: store.isPro),
                       outfit: store.data.visibleOutfit(pro: store.isPro), cups: state.cups,
                       animated: store.demo == nil && party.end == nil, reaction: store.reaction)
                    .frame(width: 110, height: 110)
                VStack(alignment: .leading, spacing: 5) {
                    Text(clock(party.start) + " – " + (party.end.map(clock) ?? L("现在")))
                        .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    Text(L("已记 %d 杯", state.cups))
                        .font(.system(.title, design: .rounded).bold()).foregroundStyle(Color.cocoa)
                    Text(L("纯酒精 %.1f 克", state.grams)).font(.headline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            layout {
                metric(L("聚会时长"), span(date.addingTimeInterval(-party.pauses.reduce(0) { $0 + $1.duration }), since: party.start))
                metric(L("平均间隔"), average(entries))
                if party.end == nil {
                    metric(L("距上次记录"), entries.last.map { span(date, since: $0.date) } ?? "—")
                }
            }
            if state.overLimit {
                Label(L("已达自定上限，先停一停"), systemImage: "hand.raised.fill")
                    .font(.callout.bold()).foregroundStyle(Color.wineAccent)
            }
        }
        .petCard()
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.system(.headline, design: .rounded)).monospacedDigit().foregroundStyle(Color.cocoa)
        }
        .frame(maxWidth: .infinity).multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }

    private func waterCard(_ party: Party, due: Date, date: Date) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 4) {
                Label(due <= date ? L("该喝点水了") : L("下次喝水"), systemImage: "drop.fill")
                    .foregroundStyle(Color.blueInk).font(.subheadline.bold())
                Text(clock(due)).font(.system(.title, design: .rounded).bold()).monospacedDigit().foregroundStyle(Color.cocoa)
                if let last = party.lastWater {
                    Text(L("上次喝水 %@", clock(last))).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                guard store.verifiedPro else { return }
                let date = now
                store.mutate { try $0.markWater(for: party.id, at: date) }
            } label: {
                Label(L("喝过水了"), systemImage: "checkmark").petButton(.mistBlue)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("party.water")
        }
        .petCard()
    }

    private var logControls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Button { store.logLast() } label: {
                    Label(L("记一杯 · %@", store.data.lastDrink.title), systemImage: "plus")
                        .multilineTextAlignment(.center).petButton()
                }
                .buttonStyle(.plain).accessibilityIdentifier("party.log")
                Button { choosing = true } label: {
                    Image(systemName: "chevron.down").font(.headline.bold())
                        .frame(width: 54, height: 54)
                        .foregroundStyle(.white).background(Color.mistBlue, in: Circle())
                }
                .accessibilityLabel(L("选择酒种"))
            }
            if let item = store.partyUndo, let id = active?.id {
                Button { store.undo(in: id) } label: {
                    Label([L("撤销"), stamp(item.date), item.drink.title].joined(separator: " · "),
                          systemImage: "arrow.uturn.backward")
                }
            }
        }
    }

    private func events(_ entries: [DrinkEntry], start: Date) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(L("记录时间线"), systemImage: "clock").font(.headline)
            if entries.isEmpty {
                Text(L("还没有记录。喝水和聊天也很好。")).font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(Array(entries.indices.reversed()), id: \.self) { index in
                let item = entries[index]
                let prior = index == 0 ? start : entries[index - 1].date
                HStack(spacing: 10) {
                    Text(clock(item.date)).monospacedDigit()
                    Image(systemName: item.drink.icon).foregroundStyle(Color.blueInk)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.drink.title).font(.subheadline.bold())
                        Text(index == 0 ? L("开始后 %@", span(item.date, since: prior)) :
                                L("间隔 %@", span(item.date, since: prior)))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Text(L("%.1f 克", item.grams)).font(.subheadline.monospacedDigit())
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).petCard()
    }

    private var preferences: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(L("喝水提醒"), isOn: Binding(get: { prefs.waterReminder }, set: setNotifications))
                .disabled(requesting).tint(Color.mistBlue)
            Stepper(L("喝水间隔 %d 分钟", prefs.waterMinutes),
                    value: Binding(get: { prefs.waterMinutes }, set: { minutes in
                        store.mutate { $0.settings.waterMinutes = minutes }
                    }), in: 5...180, step: 5)
            Text(denied ? L("请在系统设置中允许通知。") : L("此设置也适用于平时记录。"))
                .font(.footnote).foregroundStyle(.secondary)
        }
        .petCard()
    }

    private func setNotifications(_ enabled: Bool) {
        guard enabled else {
            denied = false
            store.mutate { $0.settings.waterReminder = false }
            return
        }
        requesting = true
        Task {
            let allowed = await Reminders.request()
            denied = !allowed
            if allowed { store.mutate { $0.settings.waterReminder = true } }
            requesting = false
        }
    }

    private func finish() {
        guard let party = active else { return }
        let date = max(now, party.lastWater ?? party.start)
        if store.mutate({ try $0.finishParty(party.id, at: date) }) {
            selected = party.id
            if !store.verifiedPro && store.pausedParties.isEmpty { dismiss() }
        }
    }

    private func average(_ entries: [DrinkEntry]) -> String {
        guard entries.count > 1, let first = entries.first, let last = entries.last else { return "—" }
        let seconds = last.date.timeIntervalSince(first.date) / Double(entries.count - 1)
        return L("%d 分钟", Int((seconds / 60).rounded()))
    }

    private func span(_ end: Date, since start: Date) -> String {
        L("%d 分钟", max(0, Int(end.timeIntervalSince(start) / 60)))
    }

    private func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
    private func stamp(_ date: Date) -> String { date.formatted(date: .abbreviated, time: .shortened) }
}
