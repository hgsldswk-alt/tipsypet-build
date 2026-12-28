import SwiftUI

struct ReviewNavigator: View {
    let title: String
    let identifier: String
    let hasNext: Bool
    let move: (Int) -> Void

    var body: some View {
        HStack(spacing: 4) {
            arrow(-1)
            Text(title)
                .font(.system(.headline, design: .rounded, weight: .bold))
                .foregroundStyle(Color.cocoa)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(identifier)
            arrow(1).disabled(!hasNext)
        }
    }

    private func arrow(_ step: Int) -> some View {
        Button { move(step) } label: {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                .font(.subheadline.bold())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(step < 0 ? L("上一时段") : L("下一时段"))
    }
}

struct DayPortrait: Identifiable {
    let id: Date
    let mood: PetMood
    let cups: Int
    let stage: Int
    let outfit: Int
    let future: Bool
    let stamped: Bool

    init(day: Date, data: PetData, today: Date, pro: Bool) {
        id = day
        let key = Day.key(day)
        let days = data.restDays.filter { $0 <= key }.count
        stage = Growth.stage(days: days, pro: pro)
        let item = data.outfit
        outfit = pro && Growth.outfits.indices.contains(item) && Growth.outfits[item] <= days ? item : 0
        future = day > today
        let entries = data.entries(on: day)
        cups = entries.count
        stamped = entries.isEmpty && data.restDays.contains(key)
        mood = data.mood(on: day)
    }

    var description: String {
        if future { return L("尚未到来") }
        if stamped { return L("休肝日") }
        if cups == 0 { return L("未记录") }
        return cupsText(cups) + " · " + mood.title
    }

    @MainActor var drawing: some View {
        PetArt(mood: mood, stage: stage, outfit: outfit, cups: cups, animated: false)
    }
}

struct CalendarView: View {
    @EnvironmentObject private var store: PetStore
    @State private var selection: String?
    @State private var pendingDelete: DrinkEntry?

    var body: some View {
        let today = Day.start(store.now)
        let selected = selection.flatMap { Day.date($0) } ?? today
        let range = ReviewPeriod.month.range(at: selected)
        NavigationStack {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: 16) {
                        VStack(spacing: 8) {
                            ReviewNavigator(title: ReviewPeriod.month.label(range),
                                            identifier: "calendar.month", hasNext: range.end <= today) { step in
                                if let date = Day.calendar.date(byAdding: .month, value: step, to: selected) {
                                    selection = Day.key(min(today, date))
                                }
                            }
                            MonthGrid(range: range, selected: selected, today: today) { date in
                                selection = Day.key(date)
                                withAnimation { reader.scrollTo("day.detail", anchor: .center) }
                            }
                            Divider()
                            HStack(spacing: 12) {
                                Label(L("休肝日"), systemImage: "leaf.fill").foregroundStyle(Color.blueInk)
                                Spacer()
                                Text(L("凌晨 4 点换日"))
                            }
                            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                        }
                        .petCard()
                        if selected > today {
                            Text(L("尚未到来")).petCard()
                        } else {
                            details(selected, today: today).id("day.detail")
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: 710)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: store.calendarTarget, initial: true) { _, target in
                    if let target {
                        selection = target
                        store.calendarTarget = nil
                        DispatchQueue.main.async {
                            guard selection == target else { return }
                            reader.scrollTo("day.detail", anchor: .top)
                        }
                    }
                }
            }
            .background(Color.cream.ignoresSafeArea())
            .navigationTitle(L("月历"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L("今天")) { selection = nil }.disabled(selected == today)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { store.present(.diary) } label: {
                        Label(L("一周绘日记"), systemImage: "book.pages")
                    }
                }
            }
            .alert(L("删除这条记录？"), isPresented: Binding(
                get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }
            ), presenting: pendingDelete) { entry in
                Button(L("删除"), role: .destructive) { store.delete(entry) }
                Button(L("取消"), role: .cancel) {}
            } message: { entry in
                Text(entry.drink.title + " · " + entry.date.formatted(date: .abbreviated, time: .shortened))
            }
        }
    }

    private func details(_ day: Date, today: Date) -> some View {
        let entries = store.data.entries(on: day)
        let time = Day.calendar.date(bySettingHour: 19, minute: 0, second: 0, of: day) ?? day
        let key = Day.key(day)
        let stamp = store.data.restDays.contains(key)
        let sources = Set(entries.map(\.recordedDay)).union([key]).sorted()
        let grams = entries.reduce(0.0) { $0 + $1.grams }
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text(day.formatted(.dateTime.month().day().weekday())).font(.headline).foregroundStyle(Color.cocoa)
                Spacer()
                Button {
                    guard Day.key(time) == key else { store.reload(); return }
                    store.present(.add(Day.key(store.now) == key ? store.now : time))
                } label: {
                    Label(L("补记"), systemImage: "plus.circle.fill")
                }
                .accessibilityIdentifier("calendar.add")
            }
            if entries.isEmpty {
                HStack {
                    PetArt(mood: stamp ? .rest : .sober, stage: 1, outfit: 0, cups: 0, animated: false)
                        .frame(width: 64, height: 64).accessibilityHidden(true)
                    Text(stamp ? L("盖上了一枚休肝章") : L("这一天还没有记录"))
                        .font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                Button {
                    store.mutate { data in
                        let now = store.instant
                        guard let fixed = Day.date(key), fixed <= now, data.restDays.contains(key) == stamp,
                              data.current(at: now).entries(on: fixed).isEmpty else { throw PetFailure.conflict }
                        data.setRest(!stamp, on: fixed, through: now)
                    }
                } label: {
                    Label(stamp ? L("撤销休肝") : L("标为休肝日"), systemImage: stamp ? "arrow.uturn.backward" : "leaf.fill")
                        .petButton(.mistBlue)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("calendar.rest")
            } else {
                Text(cupsText(entries.count) + " · " + L("纯酒精 %.1f g", grams))
                    .font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                ForEach(entries) { entry in
                    Divider()
                    entryRow(entry, day: day)
                }
            }
            ForEach(sources, id: \.self) { source in
                if source < Day.key(today) && (store.data.hasCheckInSource(source) || store.data.checkIns[source] != nil) {
                    Divider()
                    checkInRow(source, showDate: source != key)
                }
            }
        }
        .petCard()
    }

    private func entryRow(_ entry: DrinkEntry, day: Date) -> some View {
        let next = !Day.calendar.isDate(entry.date, inSameDayAs: day)
        let time = (next ? L("次日") + " " : "") + entry.date.formatted(date: .omitted, time: .shortened)
        return HStack(spacing: 6) {
            Button { store.present(.edit(entry)) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.drink.title).font(.body.weight(.medium)).foregroundStyle(Color.cocoa)
                    Text(time + " · " + L("%.0f ml · %.1f%% · %.1f g", entry.drink.ml, entry.drink.abv, entry.grams))
                        .font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(L("编辑记录"))
            Menu {
                Button { store.present(.edit(entry)) } label: { Label(L("编辑记录"), systemImage: "pencil") }
                Button(role: .destructive) { pendingDelete = entry } label: { Label(L("删除"), systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
            }
            .accessibilityLabel(L("编辑或删除记录"))
        }
    }

    private func checkInRow(_ key: String, showDate: Bool) -> some View {
        let check = store.data.checkIns[key]
        return Button { store.present(.checkIn(key, check)) } label: {
            HStack(spacing: 10) {
                Image(systemName: "sunrise.fill").foregroundStyle(Color.amber).font(.title2)
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("次日体感")).font(.subheadline.bold())
                    if showDate { Text(L("关联 %@ 的记录", key)).font(.caption) }
                    if let check {
                        Text(CheckInView.title(check.feeling)).font(.callout)
                        if !check.note.isEmpty { Text(check.note).font(.footnote).foregroundStyle(.secondary) }
                    } else {
                        Text(L("第二天感觉怎么样？")).font(.callout).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("calendar.checkIn")
    }
}

private struct MonthGrid: View {
    @EnvironmentObject private var store: PetStore
    @ScaledMetric(relativeTo: .caption) private var icon: CGFloat = 32
    let range: DateInterval
    let selected: Date
    let today: Date
    let select: (Date) -> Void

    var body: some View {
        let cal = Day.calendar
        let leading = (cal.component(.weekday, from: range.start) - cal.firstWeekday + 7) % 7
        let count = cal.range(of: .day, in: .month, for: range.start)?.count ?? 0
        let columns = Array(repeating: GridItem(.flexible(minimum: 0), spacing: 2), count: 7)
        LazyVGrid(columns: columns, spacing: 4) {
            ForEach(0..<7, id: \.self) { index in
                let day = (cal.firstWeekday + index - 1) % 7
                Text(cal.veryShortStandaloneWeekdaySymbols[day])
                    .font(.caption.bold()).foregroundStyle(.secondary)
                    .accessibilityLabel(cal.standaloneWeekdaySymbols[day])
            }
            ForEach(-leading..<count, id: \.self) { index in
                if index < 0 { Color.clear.frame(height: 1) }
                else {
                    let day = Day.add(index, to: range.start)
                    cell(DayPortrait(day: day, data: store.data, today: today, pro: store.isPro), number: index + 1)
                }
            }
        }
    }

    private func cell(_ portrait: DayPortrait, number: Int) -> some View {
        let chosen = portrait.id == selected
        let tint: Color = portrait.stamped ? .blueInk : .wineAccent
        let size = min(icon, 36)
        return Button { select(portrait.id) } label: {
            VStack(spacing: 1) {
                Text(String(number))
                    .font(.caption.weight(chosen || portrait.id == today ? .bold : .regular))
                    .lineLimit(1).minimumScaleFactor(0.55)
                    .foregroundStyle(portrait.id == today ? Color.wineAccent : .primary)
                ZStack {
                    if portrait.stamped {
                        Circle().strokeBorder(Color.blueInk, style: StrokeStyle(lineWidth: 1.3, dash: [3, 2]))
                        Image(systemName: "leaf.fill").font(.callout).foregroundStyle(Color.blueInk)
                            .rotationEffect(.degrees(-12))
                    } else if portrait.cups > 0 {
                        portrait.drawing
                            .overlay(alignment: .bottomTrailing) {
                                Text(String(portrait.cups)).font(.system(size: 10, weight: .bold, design: .rounded))
                                    .monospacedDigit().padding(.horizontal, 3)
                                    .foregroundStyle(.white).background(Color.wineButton, in: Capsule())
                            }
                    } else if !portrait.future {
                        Circle().fill(Color.secondary.opacity(0.2)).frame(width: 4, height: 4)
                    }
                }
                .frame(maxWidth: size).frame(height: size)
            }
            .padding(.vertical, 4).frame(maxWidth: .infinity)
            .background(tint.opacity(chosen ? 0.16 : (portrait.stamped ? 0.065 : 0)),
                        in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                if chosen { RoundedRectangle(cornerRadius: 12).strokeBorder(tint, lineWidth: 1.5) }
            }
            .contentShape(Rectangle())
            .opacity(portrait.future ? 0.32 : 1)
        }
        .buttonStyle(.plain).disabled(portrait.future)
        .accessibilityLabel(portrait.id.formatted(date: .long, time: .omitted))
        .accessibilityValue(portrait.description)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

struct CheckInView: View {
    let key: String
    let existing: CheckIn?
    @EnvironmentObject private var store: PetStore
    @Environment(\.dismiss) private var dismiss
    @State private var feeling: Int?
    @State private var note = ""
    @State private var remove = false
    @State private var loaded = false

    static func title(_ index: Int) -> String {
        switch index {
        case 0: return L("清爽")
        case 1: return L("一般")
        case 2: return L("难受")
        default: return L("很难受")
        }
    }

    var body: some View {
        let label = Day.date(key)?.formatted(date: .long, time: .omitted) ?? key
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    PetArt(mood: feeling == 0 ? .sober : .hangover,
                           stage: Growth.stage(days: store.data.restDays.count, pro: store.isPro),
                           outfit: 0, cups: 0, animated: store.demo == nil)
                        .frame(width: 126, height: 126).accessibilityHidden(true)
                    Text(L("第二天感觉怎么样？")).font(.title2.bold()).foregroundStyle(Color.cocoa)
                    Text(L("关联 %@ 的记录", label))
                        .font(.subheadline).foregroundStyle(.secondary)
                    VStack(spacing: 8) {
                        ForEach(0..<4, id: \.self) { value in
                            Button { feeling = value } label: {
                                HStack {
                                    Image(systemName: ["sun.max.fill", "cloud.sun.fill", "cloud.fill", "cloud.rain.fill"][value])
                                        .frame(width: 30)
                                    Text(Self.title(value)).font(.headline)
                                    Spacer()
                                    Image(systemName: feeling == value ? "checkmark.circle.fill" : "circle")
                                }
                                .padding(12)
                                .foregroundStyle(feeling == value ? Color.white : .cocoa)
                                .background(feeling == value ? Color.wineButton : .paper, in: RoundedRectangle(cornerRadius: 16))
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(feeling == value ? .isSelected : [])
                        }
                    }
                    TextField(L("给自己留句话（可选）"), text: $note, axis: .vertical)
                        .lineLimit(3...8).petCard()
                        .onChange(of: note) { _, value in
                            if value.count > 10000 { note = String(value.prefix(10000)) }
                        }
                    if existing != nil {
                        Button(L("删除体感和备注"), role: .destructive) { remove = true }
                    }
                }
                .padding(18).frame(maxWidth: 580).frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.cream.ignoresSafeArea())
            .navigationTitle(L("次日体感"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("保存")) {
                        guard let feeling else { return }
                        let value = CheckIn(feeling: feeling, note: note.trimmingCharacters(in: .whitespacesAndNewlines))
                        let saved = store.mutate { data in
                            try data.saveCheckIn(value, key: key, original: existing)
                        }
                        if saved { dismiss() }
                    }
                    .disabled(feeling == nil || (existing == nil && !store.data.hasCheckInSource(key)))
                    .accessibilityIdentifier("checkIn.save")
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                feeling = existing?.feeling
                note = existing?.note ?? ""
            }
            .alert(L("删除体感和备注？"), isPresented: $remove) {
                Button(L("删除"), role: .destructive) {
                    if store.mutate({ try $0.saveCheckIn(nil, key: key, original: existing) }) { dismiss() }
                }
                Button(L("取消"), role: .cancel) {}
            }
        }
    }
}
