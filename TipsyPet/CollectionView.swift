import SwiftUI

struct RoomPortrait<Pet: View>: View {
    let theme: Int
    var ratio: CGFloat = 1.5
    @ViewBuilder var pet: () -> Pet

    var body: some View {
        PetRoom(theme: theme)
            .aspectRatio(ratio, contentMode: .fit)
            .overlay { pet().padding(.vertical, 12) }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct CollectionView: View {
    @EnvironmentObject private var store: PetStore
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.displayScale) private var displayScale
    @State private var rooms = false

    private var days: Int { store.data.restDays.count }
    private var stage: Int { store.data.stage(pro: store.isPro) }
    private var outfit: Int { store.data.visibleOutfit(pro: store.isPro) }
    private var room: Int { store.data.visibleRoom(pro: store.isPro) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    portrait
                    stages
                    Picker(L("收藏类别"), selection: $rooms) {
                        Text(L("装扮")).tag(false)
                        Text(L("房间")).tag(true)
                    }
                    .pickerStyle(.segmented)
                    inventory
                }
                .padding(16)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .background(Color.cream.ignoresSafeArea())
            .navigationTitle(L("成长图鉴"))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var portrait: some View {
        let name = Growth.stageNames[stage - 1]
        let mood = store.data.mood(on: store.now)
        return VStack(spacing: 12) {
            RoomPortrait(theme: room) {
                PetArt(mood: mood, stage: stage, outfit: outfit,
                       cups: store.data.entries(on: store.now).count, animated: store.demo == nil)
            }
            .frame(maxWidth: 480)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([name, mood.title, Growth.outfitNames[outfit], Growth.roomNames[room]].joined(separator: " · "))
            .accessibilityIdentifier("collection.pet")
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.title2.bold()).foregroundStyle(Color.cocoa)
                Spacer()
                Label(L("休肝累计 %d 天", days), systemImage: "leaf.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.blueInk)
            }
            .padding(.horizontal, 4)
        }
    }

    private var stages: some View {
        let next: Int? = stage < Growth.stages.count ? Growth.stages[stage] : nil
        let layout = dynamicType.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 4))
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("成长足迹")).font(.headline).foregroundStyle(Color.cocoa)
                Spacer()
                if let next, days < next {
                    Text(L("再休肝 %d 天长大", next - days))
                        .font(.footnote.weight(.medium)).foregroundStyle(Color.blueInk)
                } else if next == nil {
                    Text(L("已长到最后阶段")).font(.footnote).foregroundStyle(Color.blueInk)
                }
            }
            layout {
                ForEach(Growth.stages.indices, id: \.self) { index in
                    stageBadge(index)
                }
            }
            if let next, days < next {
                ProgressView(value: Double(days), total: Double(next))
                    .tint(Color.blueInk)
                    .accessibilityLabel(L("休肝天数"))
                    .accessibilityValue(String(days) + " / " + daysText(next))
            }
            if !store.isPro && stage == 2 {
                Button { store.present(.paywall) } label: {
                    Label(L("解锁后续成长、装扮和房间"), systemImage: "lock.fill")
                        .font(.subheadline.bold())
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
        .petCard()
    }

    private func stageBadge(_ index: Int) -> some View {
        let active = index + 1 == stage
        let attained = index + 1 <= stage
        let needsPro = !store.isPro && index >= 2
        let name = Growth.stageNames[index]
        let left = max(0, Growth.stages[index] - days)
        let caption = attained ? (active ? L("当前") : L("已达成")) : left > 0 ? L("还差 %d 天", left) : L("高级版")
        return VStack(spacing: 4) {
            PetArt(mood: .sober, stage: index + 1, outfit: 0, cups: 0, animated: false)
                .collectionPreview(locked: !attained)
                .frame(maxWidth: 64).frame(height: 58)
                .overlay(alignment: .topTrailing) {
                    if needsPro { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary) }
                }
            Text(name)
                .font(.caption.bold()).foregroundStyle(active ? Color.blueInk : .cocoa)
            Text(caption)
                .font(.caption2).foregroundStyle(.secondary)
        }
        .minimumScaleFactor(0.72)
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var inventory: some View {
        let names = rooms ? Growth.roomNames : Growth.outfitNames
        let thresholds = rooms ? Growth.rooms : Growth.outfits
        let width: CGFloat = dynamicType.isAccessibilitySize ? 220 : rooms ? 136 : 98
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: width), spacing: 10)], spacing: 12) {
            ForEach(names.indices, id: \.self) { index in
                tile(index: index, name: names[index], required: thresholds[index])
            }
        }
    }

    @ViewBuilder private func thumbnail(_ index: Int) -> some View {
        if rooms {
            PetRoom(theme: index)
                .aspectRatio(4 / 3, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        } else if index == 0 {
            PetArt(mood: .sober, stage: stage, outfit: 0, cups: 0, animated: false)
        } else if let image = PetImage.load("outfit_\(index)", pixels: 96 * displayScale) {
            Image(uiImage: image)
                .renderingMode(.original).resizable().scaledToFit()
                .frame(maxWidth: 96, maxHeight: 72)
                .padding(.horizontal, 4)
        }
    }

    private func tile(index: Int, name: String, required: Int) -> some View {
        let current = (rooms ? room : outfit) == index
        let needsPro = index > 0 && !store.isPro
        let left = max(0, required - days)
        let locked = needsPro || left > 0
        let status = current ? L("使用中") : left > 0 ? L("还差 %d 天", left) : needsPro ? L("高级版") : L("已解锁")
        return Button {
            if needsPro { store.present(.paywall) }
            else if !locked {
                store.mutate { data in
                    if rooms { data.room = index }
                    else { data.outfit = index }
                }
            }
        } label: {
            VStack(spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    thumbnail(index)
                        .frame(maxWidth: .infinity)
                        .frame(height: rooms ? nil : 88)
                        .collectionPreview(locked: locked)
                        .background(Color.mistBlue.opacity(rooms ? 0 : 0.12),
                                    in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    if locked || current {
                        Image(systemName: current ? "checkmark" : "lock.fill")
                            .font(.caption2.bold()).foregroundStyle(.white)
                            .frame(width: 22, height: 22)
                            .background(current ? Color.mistBlue : Color.black.opacity(0.6), in: Circle())
                    }
                }
                Text(name).font(.subheadline.bold()).foregroundStyle(Color.cocoa)
                Text(status).font(.caption.weight(.medium))
                    .foregroundStyle(current ? Color.blueInk : .secondary)
            }
            .multilineTextAlignment(.center)
            .padding(8).padding(.bottom, 4)
            .frame(maxWidth: .infinity)
            .petSurface(radius: 18)
            .overlay {
                if current {
                    RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.blueInk, lineWidth: 2)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!needsPro && left > 0)
        .accessibilityLabel(name)
        .accessibilityValue(needsPro && left > 0 ? status + " · " + L("高级版") : status)
        .accessibilityAddTraits(current ? .isSelected : [])
    }
}

private extension View {
    func collectionPreview(locked: Bool) -> some View {
        saturation(locked ? 0.25 : 1)
            .brightness(locked ? -0.32 : 0)
    }
}
