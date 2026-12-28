import SwiftUI
import UIKit
import Photos

struct DiaryView: View {
    @EnvironmentObject private var store: PetStore
    @Environment(\.dismiss) private var dismiss
    @State private var focus: Date?
    @State private var picture: UIImage?
    @State private var description = ""
    @State private var paywall = false
    @State private var failed = false
    @State private var message: String?
    @State private var saving = false
    @State private var saved = false

    var body: some View {
        let today = Day.start(store.now)
        let range = ReviewPeriod.week.range(at: min(focus ?? today, today))
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    ReviewNavigator(title: ReviewPeriod.week.label(range),
                                    identifier: "diary.week", hasNext: range.end <= today) { step in
                        focus = Day.add(step * 7, to: range.start)
                    }
                    .disabled(saving)
                    if let picture {
                        Image(uiImage: picture).resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                            .shadow(color: .black.opacity(0.08), radius: 12, y: 6)
                            .accessibilityLabel(description)
                            .accessibilityIdentifier("diary.image")
                        actions(picture)
                        if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                    } else if failed {
                        Text(L("生成图片失败。"))
                        Button(L("重试")) { render(range) }
                    } else {
                        ProgressView()
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 18)
                .frame(maxWidth: 500).frame(maxWidth: .infinity)
            }
            .background(Color.cream.ignoresSafeArea())
            .navigationTitle(L("一周绘日记"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("完成")) { dismiss() }
                }
            }
            .onChange(of: range, initial: true) { _, value in render(value) }
            .onChange(of: store.isPro) { _, _ in render(range) }
            .onChange(of: store.data) { _, _ in render(range) }
            .onChange(of: today) { _, _ in render(range) }
            .sheet(isPresented: $paywall) { PaywallView() }
        }
    }

    private func actions(_ image: UIImage) -> some View {
        VStack(spacing: 12) {
            ShareLink(item: Image(uiImage: image),
                      preview: SharePreview(Text(L("一周绘日记")), image: Image(uiImage: image))) {
                Label(store.isPro ? L("分享高清图") : L("分享绘日记"), systemImage: "square.and.arrow.up")
                    .petButton()
            }
            .buttonStyle(.plain)
            HStack {
                Button { save(image) } label: {
                    Label(saved ? L("已存进相册") : L("存进相册"),
                          systemImage: saved ? "checkmark.circle.fill" : "square.and.arrow.down")
                        .petButton(.mistBlue)
                }
                .disabled(saved || saving || store.demo != nil)
                if !store.isPro {
                    Button { paywall = true } label: {
                        Label(L("解锁高清"), systemImage: "lock.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .foregroundStyle(Color.wineAccent)
                    }
                }
            }
            .buttonStyle(.plain)
            .font(.subheadline.bold())
        }
    }

    @MainActor
    private func save(_ image: UIImage) {
        guard !saving, store.demo == nil else { return }
        saving = true
        message = nil
        Task {
            defer { saving = false }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                message = L("请在系统设置中允许添加照片。")
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    _ = PHAssetChangeRequest.creationRequestForAsset(from: image)
                }
                if picture === image { saved = true }
            } catch {
                message = L("未能保存图片，请检查相册权限和可用空间。")
            }
        }
    }

    @MainActor
    private func render(_ range: DateInterval) {
        let portraits = (0..<7).map { offset in
            DayPortrait(day: Day.add(offset, to: range.start), data: store.data,
                        today: Day.start(store.now), pro: store.isPro)
        }
        let ratio: CGFloat = store.isPro ? 4 : 2
        let card = DiaryCard(title: ReviewPeriod.week.label(range), days: portraits,
                             room: store.data.visibleRoom(pro: store.isPro))
            .environment(\.displayScale, ratio)
            .environment(\.dynamicTypeSize, .large)
            .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: card)
        renderer.scale = ratio
        renderer.isOpaque = true
        picture = renderer.uiImage
        saved = false
        message = nil
        failed = picture == nil
        description = portraits.map {
            $0.id.formatted(.dateTime.month().day().weekday()) + " " + $0.description
        }.joined(separator: " · ")
    }
}

private struct DiaryCard: View {
    let title: String
    let days: [DayPortrait]
    let room: Int

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(L("一周绘日记")).font(.system(size: 23, weight: .heavy, design: .rounded))
                Spacer(minLength: 0)
                Text(title).font(.system(size: 13, weight: .medium, design: .rounded))
            }
            .lineLimit(1).minimumScaleFactor(0.62)
            .frame(height: 54)
            RoomPortrait(theme: room, ratio: 328 / 178) {
                if let recent = days.last(where: { !$0.future }) { recent.drawing }
            }
            .frame(width: 328, height: 178)
            HStack(spacing: 6) {
                ForEach(days.prefix(4)) { day in item(day) }
            }
            .padding(.top, 10)
            HStack(spacing: 6) {
                ForEach(days.suffix(3)) { day in item(day) }
                summary
            }
            .padding(.top, 6)
            HStack(spacing: 6) {
                Image(systemName: "pawprint.fill").foregroundStyle(Color.wineButton)
                Text(L("微醺小兽")).font(.system(size: 13, weight: .bold))
                Spacer(minLength: 2)
                Text(L("酒后不开车，未成年人禁止饮酒。"))
                    .font(.system(size: 10)).multilineTextAlignment(.trailing)
            }
            .lineLimit(2).minimumScaleFactor(0.75).frame(height: 40)
        }
        .frame(width: 328)
        .frame(width: 360, height: 480)
        .foregroundStyle(Color.cocoa)
        .background(Color.cream)
    }

    private func item(_ day: DayPortrait) -> some View {
        let hasRecord = day.cups > 0 || day.stamped
        return VStack(spacing: 3) {
            Text(day.id.formatted(.dateTime.weekday(.abbreviated).day()))
                .font(.system(size: 11, weight: .semibold))
            ZStack {
                if day.future {
                    Image(systemName: "ellipsis").font(.title3).opacity(0.25)
                } else {
                    day.drawing.opacity(hasRecord || day.mood == .hangover ? 1 : 0.36)
                }
            }
            .frame(width: 58, height: 58)
            Text(day.future ? "—" : day.cups > 0 ? cupsText(day.cups) : day.description)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(day.stamped ? Color.blueInk : day.cups > 0 ? Color.cocoa : Color.cocoa.opacity(0.65))
        }
        .lineLimit(1).minimumScaleFactor(0.65)
        .frame(maxWidth: .infinity).frame(height: 96)
        .background(day.stamped ? Color.mistBlue.opacity(0.12) : Color.paper, in: RoundedRectangle(cornerRadius: 15))
    }

    private var summary: some View {
        VStack(spacing: 6) {
            Image(systemName: "leaf.fill").font(.system(size: 20))
            Text(String(days.filter { $0.stamped && !$0.future }.count))
                .font(.system(size: 29, weight: .heavy, design: .rounded))
            Text(L("休肝天数")).font(.system(size: 11, weight: .semibold))
                .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.center)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity).frame(height: 96)
        .background(Color.mistBlue, in: RoundedRectangle(cornerRadius: 15))
    }
}
