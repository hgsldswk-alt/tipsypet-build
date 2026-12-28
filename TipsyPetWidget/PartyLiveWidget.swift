import ActivityKit
import SwiftUI
import WidgetKit

private struct PartyPortrait: View {
    let state: PartyAttributes.ContentState
    let size: CGFloat

    var body: some View {
        let mood = PetMood.resolve(grams: state.grams, previous: 0, rest: false)
        PetArt(mood: mood, stage: state.stage ?? 1, outfit: state.outfit ?? 0,
               cups: state.cups, animated: false)
            .frame(width: size, height: size)
    }
}

struct PartyLiveWidget: Widget {
    private let link = URL(string: "tipsypet://party")
    private let water = Color(red: 0.68, green: 0.8, blue: 1)

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: PartyAttributes.self) { context in
            lockScreen(context)
                .protectedWidget()
                .foregroundStyle(Color.cocoa)
                .activityBackgroundTint(Color.cream)
                .activitySystemActionForegroundColor(Color.cocoa)
                .widgetURL(link)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 4) {
                        PartyPortrait(state: context.state, size: 34)
                        Text(L("已记 %@", cupsText(context.state.cups)))
                    }
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .font(.headline).foregroundStyle(Color.candlelight).protectedWidget()
                }
                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 4) {
                        Image(systemName: "drop.fill")
                        waterTime(context)
                    }
                    .font(.headline).foregroundStyle(water).protectedWidget()
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(caption(context))
                        Spacer()
                        Text(context.isStale ? L("该喝点水了") : L("下次喝水")).foregroundStyle(water)
                    }
                    .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.7)
                    .protectedWidget()
                }
            } compactLeading: {
                HStack(spacing: 2) {
                    PartyPortrait(state: context.state, size: 21)
                    Text(verbatim: String(context.state.cups)).monospacedDigit()
                }
                .foregroundStyle(Color.candlelight)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L("已记 %@", cupsText(context.state.cups)))
                .protectedWidget()
            } compactTrailing: {
                HStack(spacing: 2) {
                    Image(systemName: "drop.fill").font(.caption2)
                    waterTime(context).font(.caption.bold())
                }
                .foregroundStyle(water).frame(maxWidth: 65).protectedWidget()
            } minimal: {
                ZStack(alignment: .bottomTrailing) {
                    PartyPortrait(state: context.state, size: 23)
                    if context.isStale {
                        Image(systemName: "drop.fill").font(.caption2).foregroundStyle(water)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(context.isStale ? L("该喝点水了") : L("聚会模式"))
                .protectedWidget()
            }
            .widgetURL(link)
            .keylineTint(Color.mistBlue)
        }
    }

    private func lockScreen(_ context: ActivityViewContext<PartyAttributes>) -> some View {
        HStack(spacing: 10) {
            PartyPortrait(state: context.state, size: 64)
                .background(Color.paper, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(L("聚会模式")).font(.caption.bold()).foregroundStyle(.secondary)
                Text(L("已记 %@", cupsText(context.state.cups))).font(.title3.bold())
                Text(caption(context)).font(.caption).lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 5) {
                Label(context.isStale ? L("该喝点水了") : L("下次喝水"), systemImage: "drop.fill")
                    .font(.caption.bold())
                waterTime(context).font(.title2.bold())
            }
            .foregroundStyle(Color.blueInk)
        }
        .lineLimit(1).minimumScaleFactor(0.7).monospacedDigit().padding(14)
    }

    private func caption(_ context: ActivityViewContext<PartyAttributes>) -> String {
        if context.state.overLimit { return L("已达自定上限，先停一停") }
        return L("纯酒精 %.1f 克", context.state.grams)
    }

    private func waterTime(_ context: ActivityViewContext<PartyAttributes>) -> some View {
        Group {
            if context.isStale { Text(L("现在")) }
            else { Text(context.state.nextWater, style: .time) }
        }
        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.64)
    }
}
