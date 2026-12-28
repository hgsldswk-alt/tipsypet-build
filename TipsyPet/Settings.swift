import SwiftUI
import StoreKit
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var store: PetStore
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var guide = false
    @State private var denied = false
    @State private var requesting = false
    private var prefs: Settings { store.data.settings }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if store.isPro {
                        Label(L("高级版已解锁"), systemImage: "checkmark.seal.fill").foregroundStyle(Color.blueInk)
                    } else {
                        Button { store.present(.paywall) } label: {
                            Label(L("查看高级版"), systemImage: "sparkles")
                        }
                    }
                    Button(L("恢复购买")) { Task { await store.purchase(restore: true) } }.disabled(store.purchasing)
                    if !store.isPro && store.pendingApproval {
                        Text(L("正在等待购买批准。")).font(.footnote).foregroundStyle(.secondary)
                    }
                    if let text = store.purchaseMessage { Text(text).font(.footnote).foregroundStyle(.secondary) }
                }
                Section {
                    NavigationLink { GoalsView() } label: { Label(L("目标和单价"), systemImage: "slider.horizontal.3") }
                    NavigationLink { BackupView() } label: { Label(L("备份与迁移"), systemImage: "externaldrive") }
                    Button { guide = true } label: { Label(L("小组件"), systemImage: "rectangle.grid.2x2") }
                    Toggle(L("触感反馈"), isOn: setting(\.haptics)).tint(Color.mistBlue)
                    Picker(L("外观"), selection: setting(\.appearance)) {
                        Text(L("跟随系统")).tag(0)
                        Text(L("浅色")).tag(1)
                        Text(L("深色")).tag(2)
                    }
                }
                reminders
                Section {
                    Text(L("每天凌晨 4 点换日。酒精克数按容量 × 酒精体积分数 × 0.8 估算，请按包装调整杯型。"))
                    Text(L("小兽的表情仅用于日记，不代表实际身体状态，不估算血液酒精浓度或判断能否驾车。"))
                    Text(L("酒后勿驾车，未成年人禁止饮酒。")).fontWeight(.semibold)
                } header: { Text(L("记录说明")) }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden).background(Color.cream)
            .navigationTitle(L("设置"))
            .sheet(isPresented: $guide) { WidgetGuide() }
            .task(id: phase) {
                guard phase == .active, store.demo == nil else { return }
                if prefs.waterReminder || prefs.restReminder || prefs.morningReminder {
                    denied = !(await Reminders.allowed())
                }
            }
        }
    }

    private var reminders: some View {
        Section {
            Toggle(L("休肝日提醒"), isOn: permission(\.restReminder)).tint(Color.mistBlue).disabled(requesting)
            if prefs.restReminder {
                DatePicker(L("提醒时间"), selection: time(\.restHour, \.restMinute), displayedComponents: .hourAndMinute)
            }
            Toggle(L("喝水提醒"), isOn: permission(\.waterReminder)).tint(Color.mistBlue).disabled(requesting)
            if prefs.waterReminder {
                Stepper(L("喝水间隔 %d 分钟", prefs.waterMinutes), value: setting(\.waterMinutes), in: 5...180, step: 5)
            }
            Toggle(L("漏记时次日提醒"), isOn: permission(\.morningReminder)).tint(Color.mistBlue).disabled(requesting)
            if prefs.morningReminder {
                DatePicker(L("次日提醒时间"), selection: time(\.morningHour, \.morningMinute), displayedComponents: .hourAndMinute)
            }
            Toggle(L("在通知中显示提醒详情"), isOn: setting(\.detailedReminders)).tint(Color.mistBlue)
            if denied {
                Button(L("请在系统设置中允许通知。")) {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
        } header: { Text(L("本地提醒")) } footer: {
            Text(L("平时从最后一杯算起，聚会中从开始或上次喝水算起。"))
            Text(L("开启详情后，锁屏通知可能显示休肝日或漏记情况。"))
        }
    }

    private func setting<T>(_ key: WritableKeyPath<Settings, T>) -> Binding<T> {
        Binding(get: { prefs[keyPath: key] }, set: { value in
            store.mutate { $0.settings[keyPath: key] = value }
        })
    }

    private func permission(_ key: WritableKeyPath<Settings, Bool>) -> Binding<Bool> {
        Binding(get: { prefs[keyPath: key] }, set: { value in
            if !value {
                store.mutate { $0.settings[keyPath: key] = false }
                return
            }
            requesting = true
            Task {
                let granted = await Reminders.request()
                denied = !granted
                if granted { store.mutate { $0.settings[keyPath: key] = true } }
                requesting = false
            }
        })
    }

    private func time(_ hour: WritableKeyPath<Settings, Int>, _ minute: WritableKeyPath<Settings, Int>) -> Binding<Date> {
        Binding(get: {
            Day.calendar.date(bySettingHour: prefs[keyPath: hour], minute: prefs[keyPath: minute],
                              second: 0, of: store.now) ?? store.now
        }, set: { date in
            store.mutate { value in
                value.settings[keyPath: hour] = Day.calendar.component(.hour, from: date)
                value.settings[keyPath: minute] = Day.calendar.component(.minute, from: date)
            }
        })
    }
}

private struct GoalsView: View {
    @EnvironmentObject private var store: PetStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft = Settings()
    @State private var weight = ""
    @State private var price = ""
    @State private var loaded = false

    private var cost: Double? { DecimalInput.number(price) }
    private var kg: Double? { DecimalInput.number(weight) }
    private var valid: Bool {
        guard let cost, (0...1_000_000).contains(cost) else { return false }
        return weight.isEmpty || (kg.map { (20...500).contains($0) } ?? false)
    }

    var body: some View {
        Form {
            Section {
                Stepper(L("每周休肝 %d 天", draft.weeklyRest), value: $draft.weeklyRest, in: 0...7)
                Stepper(L("单次上限 %.0f 克", draft.limit), value: $draft.limit, in: 1...500, step: 1)
                DecimalInput(title: L("每杯默认单价"), value: $price)
            } footer: {
                Text(L("单价用于未修改的杯型和节省估算。到达上限时提醒暂停，上限不代表安全饮酒量。"))
            }
            Section {
                Picker(L("性别"), selection: $draft.sex) {
                    Text(L("不填")).tag(0)
                    Text(L("女")).tag(1)
                    Text(L("男")).tag(2)
                }
                DecimalInput(title: L("体重 (kg)"), value: $weight)
                Text(draft.referenceLine).font(.footnote).foregroundStyle(.secondary)
            } header: { Text(L("提示线 · 选填")) } footer: {
                Text(L("仅用于标注自己的提示线。可随时清空，不做医学判断。"))
            }
            if valid, let cost {
                Section {
                    LabeledContent(L("每杯默认单价"), value: DecimalInput.text(cost))
                    if let kg { LabeledContent(L("体重 (kg)"), value: DecimalInput.text(kg)) }
                } header: { Text(L("将保存的数值")) }
            } else {
                Text(L("请检查单价和体重。体重可不填，范围 20–500 kg。")).foregroundStyle(Color.wineAccent)
            }
        }
        .scrollContentBackground(.hidden).background(Color.cream)
        .navigationTitle(L("目标和单价")).navigationBarTitleDisplayMode(.inline)
        .onAppear {
            store.editingGoals = true
            guard !loaded else { return }
            draft = store.data.settings
            weight = draft.weight.map { DecimalInput.text($0) } ?? ""
            price = DecimalInput.text(draft.unitPrice)
            loaded = true
        }
        .onDisappear {
            store.editingGoals = false
            store.resumeRoute()
        }
        .onChange(of: weight) { _, _ in draft.weight = kg }
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(L("保存")) {
                    guard let cost, valid else { return }
                    if store.mutate({ data in
                        data.settings.weeklyRest = draft.weeklyRest
                        data.settings.limit = draft.limit
                        data.settings.unitPrice = cost
                        data.settings.sex = draft.sex
                        data.settings.weight = kg
                    }) { dismiss() }
                }.disabled(!valid)
            }
        }
    }
}

extension Settings {
    var referenceLine: String {
        var labels = [L("提示线 %.0f 克", limit)]
        if sex != 0 { labels.append(sex == 1 ? L("女") : L("男")) }
        if let weight, (20...500).contains(weight) {
            labels.append(L("%.1f 公斤", weight))
            labels.append(L("%.2f 克/公斤", limit / weight))
        }
        return labels.joined(separator: " · ")
    }
}

struct PaywallView: View {
    @EnvironmentObject private var store: PetStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    RoomPortrait(theme: 1) {
                        PetArt(mood: .rest, stage: 5, outfit: 3, cups: 0, animated: store.demo == nil)
                    }
                    .frame(maxWidth: 480)
                    Text(L("陪小兽慢慢长大")).font(.title.bold()).foregroundStyle(Color.cocoa).multilineTextAlignment(.center)
                    Text(L("一次买断，无订阅。免费版也能一直记录、回看月历、备份和导出。"))
                        .font(.subheadline).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 14) {
                        feature("leaf.fill", L("5 个成长阶段、20 件装扮、6 间小屋"))
                        feature("drop.fill", L("聚会节奏、喝水时间和实时活动"))
                        feature("lock.fill", L("中号与锁屏组件，轻点就记"))
                        feature("chart.bar.fill", L("月年统计和高清一周绘日记"))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).petCard()
                    if !store.isPro && store.pendingApproval {
                        Text(L("正在等待购买批准。")).font(.footnote)
                    }
                    if let message = store.purchaseMessage { Text(message).font(.footnote) }
                    Button {
                        guard store.demo == nil else { return }
                        Task {
                            if store.product == nil {
                                store.purchaseMessage = nil
                                await store.loadPrice()
                            } else {
                                await store.purchase(restore: false)
                            }
                        }
                    } label: {
                        Text(purchaseTitle).petButton()
                    }
                    .buttonStyle(.plain).disabled(store.purchasing || store.isPro)
                    .accessibilityIdentifier("paywall.buy")
                    Button(L("恢复购买")) { Task { await store.purchase(restore: true) } }
                        .disabled(store.purchasing)
                }.padding().frame(maxWidth: 600).frame(maxWidth: .infinity)
            }
            .background(Color.cream).navigationTitle(L("高级版")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button(L("关闭")) { dismiss() }.accessibilityIdentifier("closePaywall")
            } }
            .task {
                store.purchaseMessage = nil
                await store.loadPrice()
            }
            .onChange(of: store.isPro) { _, value in if value { dismiss() } }
        }
    }

    private var purchaseTitle: String {
        if store.purchasing { return L("处理中…") }
        if store.demo != nil { return L("一次买断 · %@", "US$3.99") }
        if let price = store.product?.displayPrice { return L("一次买断 · %@", price) }
        return L("获取价格")
    }

    private func feature(_ symbol: String, _ text: String) -> some View {
        Label { Text(text).font(.subheadline.bold()) } icon: {
            Image(systemName: symbol).foregroundStyle(Color.blueInk)
        }
    }
}
