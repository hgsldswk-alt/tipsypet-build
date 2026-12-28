import ActivityKit
import Combine
import StoreKit
import UIKit
import UserNotifications
import WidgetKit

final class NoticeRouter: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, ObservableObject {
    @Published var route: URL?

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse) async {
        guard let text = response.notification.request.content.userInfo["route"] as? String,
              let url = URL(string: text), url.scheme == "tipsypet" else { return }
        await MainActor.run { route = url }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        ProcessInfo.processInfo.arguments.contains("-demo") ? [] : [.banner, .sound]
    }
}

@MainActor
final class PartyBridge: ObservableObject {
    static let shared = PartyBridge()
    static var verifiedPro: Bool?
    @Published private(set) var problem: String?
    private static var pending: Task<Void, Never>?
    private static let presentedKey = "tipsyPet.presentedParty"

    static func sync(_ data: PetData, retry: Bool = false) {
        guard !ProcessInfo.processInfo.arguments.contains("-demo") else { return }
        let previous = pending
        pending = Task {
            await previous?.value
            let latest = (try? Disk.read()) ?? data
            await reconcile(latest.current(at: Date()), retry: retry)
        }
    }

    static func waitForUpdates() async {
        await pending?.value
    }

    private static func reconcile(_ data: PetData, retry: Bool) async {
        let running = Activity<PartyAttributes>.activities
        if verifiedPro == nil && data.activeParty != nil { return }
        let session = verifiedPro == true ? data.activeParty : nil
        let match = running.first { $0.attributes.sessionID == session?.id }
        for old in running where old.id != match?.id {
            await old.end(nil, dismissalPolicy: .immediate)
        }
        guard let session else {
            UserDefaults.standard.removeObject(forKey: presentedKey)
            shared.problem = nil
            return
        }
        let state = session.activityState(in: data)
        let content = ActivityContent(state: state, staleDate: state.nextWater)
        if let match {
            if match.content.state != state { await match.update(content) }
            shared.problem = nil
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            shared.problem = L("实时活动已关闭。可在系统设置中开启。")
            return
        }
        if !retry, UserDefaults.standard.string(forKey: presentedKey) == session.id.uuidString {
            shared.problem = L("锁屏实时活动已结束。")
            return
        }
        do {
            let attributes = PartyAttributes(sessionID: session.id)
            _ = try Activity<PartyAttributes>.request(attributes: attributes, content: content, pushType: nil)
            UserDefaults.standard.set(session.id.uuidString, forKey: presentedKey)
            shared.problem = nil
        } catch {
            shared.problem = L("无法启动实时活动，仍可在这里查看聚会记录。")
        }
    }
}

extension PetStore {
    static let unlockID = "com.hgsldswk.tipsypet.unlock"

    func setPro(_ value: Bool) {
        guard demo == nil else { return }
        entitlementRequest = UUID()
        entitlementRetry?.cancel()
        entitlementRetry = nil
        verifiedPro = value
        PartyBridge.verifiedPro = value
        PartyBridge.sync(rawData)
        if value {
            pendingApproval = false
            purchaseMessage = nil
        }
        if isPro == value && AccessCache.unlocked == value { return }
        AccessCache.unlocked = value
        isPro = value
        WidgetCenter.shared.reloadAllTimelines()
    }

    func listenForPurchases() async {
        guard demo == nil else { return }
        for await event in StoreKit.Transaction.updates {
            guard !Task.isCancelled else { return }
            switch event {
            case .verified(let transaction) where transaction.productID == Self.unlockID &&
                    transaction.productType == .nonConsumable:
                setPro(transaction.revocationDate == nil)
                await transaction.finish()
            case .unverified(let transaction, _) where transaction.productID == Self.unlockID:
                verificationFailed(retry: true)
            default: break
            }
        }
    }

    private func verificationFailed(retry: Bool) {
        entitlementRequest = UUID()
        verifiedPro = false
        PartyBridge.verifiedPro = false
        PartyBridge.sync(rawData)
        purchaseMessage = L("暂时无法验证购买，稍后将重新检查。")
        guard retry, entitlementRetry == nil else { return }
        entitlementRetry = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(30)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            self.entitlementRetry = nil
            await self.refreshEntitlements(retry: false)
        }
    }

    @discardableResult
    func refreshEntitlements(retry: Bool = true) async -> Bool? {
        guard demo == nil else { return nil }
        let request = UUID()
        entitlementRequest = request
        var unlocked = false
        var unverified = false
        for await result in StoreKit.Transaction.currentEntitlements {
            switch result {
            case .verified(let transaction) where transaction.productID == Self.unlockID &&
                    transaction.productType == .nonConsumable && transaction.revocationDate == nil:
                unlocked = true
            case .unverified(let transaction, _) where transaction.productID == Self.unlockID:
                unverified = true
            default: break
            }
        }
        guard !Task.isCancelled, request == entitlementRequest else { return nil }
        if !unlocked && unverified {
            verificationFailed(retry: retry)
            return nil
        }
        setPro(unlocked)
        if purchaseMessage == L("暂时无法验证购买，稍后将重新检查。") { purchaseMessage = nil }
        return unlocked
    }

    func loadPrice() async {
        guard demo == nil, product == nil else { return }
        do {
            let available = try await Product.products(for: [Self.unlockID])
            product = available.first { $0.id == Self.unlockID && $0.type == .nonConsumable }
        } catch {
            product = nil
        }
        if product == nil { purchaseMessage = L("暂时无法读取价格，请稍后重试。") }
    }

    func purchase(restore: Bool) async {
        guard !purchasing, demo == nil else { return }
        purchasing = true
        purchaseMessage = nil
        defer { purchasing = false }
        do {
            if restore {
                try await AppStore.sync()
                if let restored = await refreshEntitlements() {
                    purchaseMessage = restored ? L("购买已恢复") : L("没有找到可恢复的购买。")
                }
                return
            }
            await loadPrice()
            guard let product else { return }
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                guard transaction.productID == Self.unlockID, transaction.productType == .nonConsumable,
                      transaction.revocationDate == nil else {
                    purchaseMessage = L("购买验证失败，请稍后恢复购买。")
                    return
                }
                setPro(true)
                await transaction.finish()
            case .success(.unverified(_, _)):
                verificationFailed(retry: true)
            case .pending:
                pendingApproval = !isPro
            case .userCancelled: break
            @unknown default: purchaseMessage = L("请稍后再试。")
            }
        } catch {
            purchaseMessage = L("无法完成购买或恢复，请稍后重试。")
        }
    }
}
