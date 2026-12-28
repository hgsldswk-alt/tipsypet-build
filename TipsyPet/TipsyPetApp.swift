import BackgroundTasks
import Combine
import SwiftUI
import UIKit

@main
@MainActor
struct TipsyPetApp: App {
    @StateObject private var store = PetStore()
    @UIApplicationDelegateAdaptor(NoticeRouter.self) private var router
    @Environment(\.scenePhase) private var phase

    init() {
        let bar = UITabBarAppearance()
        bar.configureWithOpaqueBackground()
        bar.backgroundColor = UIColor(Color.paper)
        bar.shadowColor = UIColor(Color.warmGray.opacity(0.25))
        let selected = UIColor(Color.wineAccent)
        let idle = UIColor(Color.mistBlue)
        for layout in [bar.stackedLayoutAppearance, bar.inlineLayoutAppearance, bar.compactInlineLayoutAppearance] {
            layout.normal.iconColor = idle
            layout.normal.titleTextAttributes = [.foregroundColor: idle]
            layout.selected.iconColor = selected
            layout.selected.titleTextAttributes = [.foregroundColor: selected]
        }
        UITabBar.appearance().standardAppearance = bar
        UITabBar.appearance().scrollEdgeAppearance = bar
        UITabBar.appearance().unselectedItemTintColor = idle
    }

    var body: some Scene {
        WindowGroup {
            PetRoot()
                .environmentObject(store)
                .environment(\.calendar, Day.calendar)
                .tint(Color.wineAccent)
                .preferredColorScheme(store.scheme)
                .task { await store.listenForPurchases() }
                .onChange(of: phase, initial: true) { _, state in
                    guard store.demo == nil else { return }
                    if state == .active {
                        store.reload()
                        store.showWidgetFeedback()
                        Task { await store.refreshEntitlements() }
                    } else if state == .background {
                        Maintenance.schedule()
                        try? Disk.shared().snapshot()
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                    store.reload()
                }
                .onReceive(NotificationCenter.default.publisher(for: .petWidgetDidChange)) { _ in store.reload() }
                .onReceive(Timer.publish(every: 15, on: .main, in: .common).autoconnect()) { _ in
                    if phase == .active { store.tick() }
                }
                .onReceive(router.$route.compactMap { $0 }) { url in
                    store.open(url)
                    DispatchQueue.main.async { router.route = nil }
                }
                .onOpenURL { store.open($0) }
        }
        .backgroundTask(.appRefresh(Maintenance.identifier)) { await Maintenance.run() }
    }
}

enum Maintenance {
    static let identifier = "com.hgsldswk.tipsypet.daily"
    static func schedule() {
        guard !ProcessInfo.processInfo.arguments.contains("-demo") else { return }
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Day.add(1, to: Day.start(Date()))
        try? BGTaskScheduler.shared.submit(request)
    }

    static func run() async {
        guard !ProcessInfo.processInfo.arguments.contains("-demo") else { return }
        schedule()
        try? Disk.shared().snapshot()
        if let fresh = try? Disk.read() { await Reminders.refresh(fresh) }
    }
}

private struct PetRoot: View {
    @EnvironmentObject private var store: PetStore

    var body: some View {
        Group {
            switch store.demo {
            case "pick": DrinkPicker()
            case "party": PartyView()
            case "diary": DiaryView()
            case "paywall": PaywallView()
            default: tabs
            }
        }
        .sheet(item: $store.screen, onDismiss: {
            store.inlineError = nil
            store.resumeRoute()
            store.showWidgetFeedback()
        }) { page in
            sheet(page).petAlert(active: true)
        }
        .petAlert(active: store.screen == nil)
    }

    @ViewBuilder private func sheet(_ page: Sheet) -> some View {
        switch page {
        case .pick: DrinkPicker()
        case .add(let date): DrinkPicker(date: date)
        case .edit(let entry): DrinkPicker(date: entry.date, entry: entry)
        case .party: PartyView()
        case .checkIn(let key, let original): CheckInView(key: key, existing: original)
        case .diary: DiaryView()
        case .paywall: PaywallView()
        }
    }

    private var tabs: some View {
        TabView(selection: $store.tab) {
            HomeView().tabItem { Label(L("小屋"), systemImage: "house.fill") }.tag(0)
            CalendarView().tabItem { Label(L("月历"), systemImage: "calendar") }.tag(1)
            StatsView().tabItem { Label(L("统计"), systemImage: "chart.bar.fill") }.tag(2)
            CollectionView().tabItem { Label(L("图鉴"), systemImage: "book.closed.fill") }.tag(3)
            SettingsView().tabItem { Label(L("设置"), systemImage: "gearshape.fill") }.tag(4)
        }
    }
}

private struct PetAlert: ViewModifier {
    @EnvironmentObject private var store: PetStore
    var active: Bool
    func body(content: Content) -> some View {
        content.alert(L("提示"), isPresented: Binding(get: { active && store.message != nil },
                                                      set: { if !$0 { store.message = nil } })) {
            Button(L("好")) { store.message = nil }
        } message: { Text(store.message ?? "") }
    }
}

private extension View {
    func petAlert(active: Bool) -> some View { modifier(PetAlert(active: active)) }
}
