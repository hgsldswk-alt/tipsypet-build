import SwiftUI

struct StatsView: View {
    @EnvironmentObject private var store: PetStore
    @State private var period = ReviewPeriod.week
    @State private var focus: Date?

    var body: some View {
        let today = Day.start(store.now)
        let span: ReviewPeriod = store.isPro ? period : .week
        let report = Insights(data: store.data, period: span, focus: min(focus ?? today, today), now: store.now)
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    periodPicker(span)
                    VStack(spacing: 14) {
                        ReviewNavigator(title: span.label(report.range), identifier: "stats.summary",
                                        hasNext: report.range.end <= today) { step in
                            focus = Day.calendar.date(byAdding: span.component, value: step, to: report.range.start)
                        }
                        HStack(alignment: .bottom, spacing: 4) {
                            metric(String(report.cups), L("杯数"))
                            Divider()
                            metric(report.grams.formatted(.number.precision(.fractionLength(0...1))), L("纯酒精（克）"))
                            Divider()
                            metric(String(report.restCount), L("休肝天数"))
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Divider()
                        TrendChart(points: report.points, period: span).id(report.range.start)
                    }
                    .petCard()
                    if report.isEmpty {
                        empty
                    } else {
                        goals(report, span: span)
                        expenses(report)
                        if report.cups > 0 {
                            weekdays(report)
                            breakdown(report)
                        }
                    }
                    Button { store.present(.diary) } label: {
                        Label(L("一周绘日记"), systemImage: "book.pages.fill")
                            .petButton()
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("stats.diary")
                }
                .padding(16)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(Color.cream.ignoresSafeArea())
            .navigationTitle(L("统计"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if report.range.end <= today {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(L("回到当前")) { focus = nil }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { store.present(.diary) } label: {
                        Label(L("一周绘日记"), systemImage: "book.pages")
                    }
                }
            }
        }
    }

    private func periodPicker(_ span: ReviewPeriod) -> some View {
        HStack(spacing: 4) {
            ForEach(ReviewPeriod.allCases, id: \.self) { candidate in
                let locked = candidate != .week && !store.isPro
                Button {
                    if locked { store.present(.paywall) }
                    else {
                        period = candidate
                        focus = nil
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(candidate.title).font(.subheadline.bold())
                        if locked { Image(systemName: "lock.fill").font(.caption2) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 40)
                    .foregroundStyle(candidate == span ? Color.white : .cocoa)
                    .background(candidate == span ? Color.wineButton : .clear, in: Capsule())
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityValue(locked ? L("高级版") : "")
                .accessibilityAddTraits(candidate == span ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Color.paper, in: Capsule())
    }

    private var empty: some View {
        VStack(spacing: 10) {
            PetArt(mood: .sober, stage: 1, outfit: 0, cups: 0, animated: false)
                .frame(width: 98, height: 98).accessibilityHidden(true)
            Text(L("这段时间还没有记录")).font(.headline).foregroundStyle(Color.cocoa)
            Text(L("也可以在月历里为休肝日盖章。")).font(.subheadline).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(.vertical, 10)
    }

    private func metric(_ value: String, _ title: String, color: Color = .cocoa) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(Color.warmGray)
                .fixedSize(horizontal: false, vertical: true)
            Text(value).font(.system(.title2, design: .rounded, weight: .bold))
                .foregroundStyle(color).monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
        }
        .frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }

    private func goals(_ report: Insights, span: ReviewPeriod) -> some View {
        let settings = store.data.settings
        let average = span == .week ? Double(report.restCount) : report.restsPerWeek
        let actual = average.formatted(.number.precision(.fractionLength(0...1)))
        return VStack(alignment: .leading, spacing: 12) {
            Label(L("我的目标"), systemImage: "leaf.fill").font(.headline)
            HStack(alignment: .firstTextBaseline) {
                Text(span == .week ? L("每周休肝") : L("平均每周休肝"))
                Spacer()
                Text(actual + " / " + daysText(settings.weeklyRest)).bold().monospacedDigit()
            }
            if settings.weeklyRest > 0 {
                ProgressView(value: min(1, average / Double(settings.weeklyRest)))
                    .tint(Color.blueInk).accessibilityHidden(true)
            }
            if span != .week {
                Text(L("按已过天数折算为每 7 天的休肝天数。")).font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            HStack(alignment: .firstTextBaseline) {
                Text(L("单次上限"))
                Spacer()
                Text(L("%.1f g", settings.limit)).bold().monospacedDigit()
            }
            Text(L("单日最高 %.1f g，超过上限 %d 天", report.highest, report.overLimit))
                .font(.subheadline).foregroundStyle(.secondary)
            if report.parties > 0 {
                Text(L("共 %d 场聚会，超过上限 %d 场（按开始日归入）", report.parties, report.partiesOverLimit))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .font(.subheadline).petCard()
    }

    private func money(_ value: Double) -> String {
        guard let code = Locale.current.currency?.identifier else {
            return value.formatted(.number.precision(.fractionLength(0...2)))
        }
        return value.formatted(.currency(code: code))
    }

    private func expenses(_ report: Insights) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(L("花销与热量"), systemImage: "wallet.pass.fill").font(.headline)
            HStack(alignment: .bottom) {
                metric(money(report.spending), L("总花销"))
                metric(L("%.0f kcal", report.energy), L("酒精热量"))
            }
            Divider()
            HStack(alignment: .bottom) {
                metric(money(report.savings), L("估计节省"), color: .blueInk)
                metric(report.savedEnergy.map { L("%.0f kcal", $0) } ?? "—", L("估计减少热量"), color: .blueInk)
            }
            Text(L("假设每个休肝日少一杯，按设置单价和截至当期的历史平均每杯酒精量估算。仅计酒精，每克约 7 千卡。"))
                .font(.caption).foregroundStyle(.secondary)
        }
        .petCard()
    }

    private func weekdays(_ report: Insights) -> some View {
        let cal = Day.calendar
        let most = report.mostCommonWeekdays
        let peak = max(1, report.weekdays.max() ?? 0)
        let order = (0..<7).map { (cal.firstWeekday + $0 - 1) % 7 }
        let names = order.filter { most.contains($0) }.map { cal.shortStandaloneWeekdaySymbols[$0] }
        return VStack(alignment: .leading, spacing: 12) {
            Text(L("各星期几的饮酒天数")).font(.headline)
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(order, id: \.self) { index in
                    let count = report.weekdays[index]
                    VStack(spacing: 6) {
                        Text(String(count)).font(.caption.bold()).monospacedDigit()
                        Capsule()
                            .fill(most.contains(index) ? Color.wineAccent : Color.mistBlue)
                            .frame(width: 16, height: max(3, 60 * CGFloat(count) / CGFloat(peak)))
                            .opacity(count == 0 ? 0.15 : 1)
                        Text(cal.veryShortStandaloneWeekdaySymbols[index]).font(.caption.bold()).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(cal.standaloneWeekdaySymbols[index])
                    .accessibilityValue(daysText(count))
                }
            }
            Text(L("最常记录饮酒的日子：%@", names.joined(separator: " · ")))
                .font(.footnote).foregroundStyle(.secondary)
        }
        .petCard()
    }

    private func breakdown(_ report: Insights) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("酒种分布")).font(.headline)
            ForEach(report.mix) { item in
                let ratio = Double(item.count) / Double(max(1, report.cups))
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.id).font(.subheadline)
                        Spacer()
                        Text(cupsText(item.count) + " · " + ratio.formatted(.percent.precision(.fractionLength(0))))
                            .monospacedDigit().font(.caption.bold())
                    }
                    ProgressView(value: ratio).tint(Color.blueInk).accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .petCard()
    }
}

private struct TrendChart: View {
    let points: [Insights.Point]
    let period: ReviewPeriod
    @State private var selected: Date?

    var body: some View {
        let peak = max(1, points.map(\.grams).max() ?? 0)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(period == .year ? L("每月纯酒精") : L("每日纯酒精")).font(.subheadline.bold())
                Spacer()
                Label(L("休肝日"), systemImage: "leaf.fill").foregroundStyle(Color.blueInk).font(.caption)
            }
            HStack(alignment: .bottom, spacing: period == .month ? 2 : 6) {
                ForEach(points) { point in
                    let chosen = selected == point.id
                    Button {
                        selected = chosen ? nil : point.id
                    } label: {
                        VStack(spacing: 3) {
                            Capsule().fill(Color.secondary.opacity(point.future ? 0.04 : 0.09))
                                .overlay(alignment: .bottom) {
                                    if point.grams > 0 {
                                        Capsule().fill(Color.wineAccent)
                                            .frame(height: max(4, CGFloat(point.grams / peak) * 88))
                                    }
                                }
                                .overlay {
                                    if chosen { Capsule().strokeBorder(Color.primary, lineWidth: 1.5) }
                                }
                                .frame(maxWidth: 23).frame(height: 88)
                            Circle().fill(point.restCount > 0 ? Color.blueInk : .clear).frame(width: 6, height: 6)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(point.future).accessibilityHidden(point.future)
                    .accessibilityLabel(date(point))
                    .accessibilityValue(summary(point))
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            if let current = points.first(where: { $0.id == selected }) {
                Text(date(current) + " · " + summary(current)).font(.caption.weight(.medium))
            } else if let first = points.first, let last = points.last {
                HStack {
                    Text(date(first))
                    Spacer()
                    Text(date(points[points.count / 2]))
                    Spacer()
                    Text(date(last))
                }
                .font(.caption).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
    }

    private func date(_ point: Insights.Point) -> String {
        let style = Date.FormatStyle(calendar: Day.calendar, timeZone: Day.calendar.timeZone)
        return period == .year ? point.id.formatted(style.month(.abbreviated)) : point.id.formatted(style.month().day())
    }

    private func summary(_ point: Insights.Point) -> String {
        if point.restCount == 0 && point.cups == 0 { return L("未记录") }
        return [cupsText(point.cups), L("%.1f g", point.grams), restText(point.restCount)].joined(separator: " · ")
    }
}
