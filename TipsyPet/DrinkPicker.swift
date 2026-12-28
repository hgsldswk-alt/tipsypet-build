import SwiftUI

extension Drink {
    var measure: String {
        let volume = ml.formatted(.number.precision(.fractionLength(0...2)))
        let strength = abv.formatted(.number.precision(.fractionLength(0...2)))
        return "\(volume) ml · \(strength)%"
    }
}

struct DrinkPicker: View {
    @EnvironmentObject private var store: PetStore
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Drink?
    @State private var date: Date?
    @State private var editing: Drink?
    @State private var query = ""
    @State private var removing = false
    @State private var showTime = false
    @State private var saveError: String?
    let entry: DrinkEntry?

    init(date: Date? = nil, entry: DrinkEntry? = nil) {
        _date = State(initialValue: date)
        _selected = State(initialValue: entry?.drink)
        _showTime = State(initialValue: date != nil)
        self.entry = entry
    }

    private var drink: Drink { selected ?? store.data.lastDrink }
    private var choices: [Drink] {
        let list = store.data.menu
        return query.isEmpty ? list : list.filter { $0.title.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    preview
                    HStack {
                        Label(L("酒种与杯型"), systemImage: "wineglass").font(.headline).foregroundStyle(Color.cocoa)
                        Spacer()
                        Button {
                            editing = Drink(id: UUID().uuidString, name: "", ml: 330, abv: 5, price: store.data.settings.unitPrice)
                        } label: {
                            Label(L("自建"), systemImage: "plus.circle.fill").font(.headline)
                        }.frame(minHeight: 44).accessibilityIdentifier("drink.create")
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 146), spacing: 12)], spacing: 12) {
                        ForEach(choices) { item in tile(item) }
                    }
                    if choices.isEmpty {
                        ContentUnavailableView.search(text: query)
                    }
                    if entry != nil {
                        Button(L("删除记录"), role: .destructive) { removing = true }
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                }
                .padding(16).frame(maxWidth: 780).frame(maxWidth: .infinity)
            }
            .background(Color.cream)
            .navigationTitle(entry == nil ? L("选酒种") : L("编辑记录"))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: L("搜索酒种"))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(L("关闭")) { dismiss() } } }
            .safeAreaInset(edge: .bottom) { saveButton }
            .sheet(item: $editing) { item in
                RecipeEditor(drink: item, saved: { chosen in
                    selected = chosen
                    query = ""
                })
            }
            .confirmationDialog(L("删除这杯记录？"), isPresented: $removing, titleVisibility: .visible) {
                Button(L("删除"), role: .destructive) {
                    if let entry {
                        if store.delete(entry, inline: true) { dismiss() }
                        else { saveError = store.inlineError }
                    }
                }
                Button(L("取消"), role: .cancel) {}
            }
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text(drink.title).font(.title3.bold()).foregroundStyle(Color.cocoa)
                    Text(drink.measure).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing) {
                    Text(L("纯酒精")).font(.caption).foregroundStyle(.secondary)
                    Text(L("%.1f 克", drink.grams)).font(.headline).foregroundStyle(Color.cocoa)
                }
            }
            Divider()
            if showTime {
                DatePicker(L("记录时间"), selection: Binding(get: { date ?? store.instant }, set: { date = $0 }),
                           in: ...store.instant, displayedComponents: [.date, .hourAndMinute])
                    .datePickerStyle(.compact)
            } else {
                Button {
                    date = store.instant
                    showTime = true
                } label: {
                    Label(L("现在 · 修改时间或补记"), systemImage: "clock.arrow.circlepath")
                }.font(.subheadline.bold())
            }
            if (entry == nil || entry?.date != date), store.rawData.restDays.contains(Day.key(date ?? store.instant)) {
                Text(L("保存后会取消当天的休肝章。")).font(.footnote).foregroundStyle(Color.amber)
            }
        }.petCard()
    }

    private func tile(_ item: Drink) -> some View {
        let chosen = item.id == drink.id && item == drink
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: item.icon)
                    .foregroundStyle(chosen ? Color.wineAccent : Color.blueInk)
                    .padding(8).background((chosen ? Color.wineAccent : .blueInk).opacity(0.12), in: Circle())
                    .accessibilityHidden(true)
                if chosen { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.wineAccent) }
                Spacer(minLength: 0)
                Button { editing = item } label: {
                    Image(systemName: "slider.horizontal.3").frame(width: 40, height: 44)
                }
                .accessibilityLabel(L("修改杯型 · %@", item.title))
            }
            Button { selected = item } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.title).font(.headline).foregroundStyle(Color.cocoa).multilineTextAlignment(.leading)
                    Text(item.measure).font(.caption).foregroundStyle(.secondary)
                    Text(L("%.1f 克", item.grams)).font(.caption.bold()).foregroundStyle(Color.blueInk)
                }
                .frame(maxWidth: .infinity, minHeight: 70, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected : [])
            .accessibilityIdentifier("pick." + item.id)
        }
        .padding(.horizontal, 13).padding(.vertical, 8)
        .petSurface(radius: 19)
        .overlay {
            if chosen { RoundedRectangle(cornerRadius: 19, style: .continuous).strokeBorder(Color.wineAccent, lineWidth: 2) }
        }
    }

    private var saveButton: some View {
        VStack(spacing: 8) {
            if let saveError { Text(saveError).font(.footnote).foregroundStyle(Color.wineAccent) }
            Button {
                if store.record(drink, at: date ?? store.instant, replacing: entry, inline: true) { dismiss() }
                else { saveError = store.inlineError }
            } label: {
                Text(entry == nil ? L("记录 · %@", drink.title) : L("保存修改")).petButton()
            }
            .buttonStyle(.plain).accessibilityIdentifier("pick.save")
        }
        .padding(.horizontal).padding(.vertical, 10).background(.regularMaterial)
    }
}

struct DecimalInput: View {
    let title: String
    @Binding var value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                Spacer()
                TextField(title, text: $value)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.decimalPad)
                    .accessibilityLabel(title)
            }
            if !value.isEmpty, Self.number(value) == nil {
                Text(L("数字格式不符或有歧义。请去掉分组符，用“%@”作小数点。小数恰有三位时可在末尾加一个 0。",
                       Locale.current.decimalSeparator ?? "."))
                    .font(.footnote).foregroundStyle(Color.wineAccent)
            }
        }
    }

    nonisolated static func text(_ value: Double, locale: Locale = .current) -> String {
        let result = value.formatted(.number.locale(locale).grouping(.never).precision(.significantDigits(1...17)))
        return number(result, locale: locale) == nil ? result + "0" : result
    }

    nonisolated static func number(_ text: String, locale: Locale = .current) -> Double? {
        guard text.utf8.count <= 128 else { return nil }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        let decimal = formatter.decimalSeparator ?? "."
        let grouping = formatter.groupingSeparator ?? ","
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: decimal)
        guard parts.count <= 2, !parts.contains("") else { return nil }
        let groups = parts[0].components(separatedBy: grouping)
        guard !groups.contains("") else { return nil }
        if groups.count > 1 {
            let last = formatter.groupingSize
            let secondary = formatter.secondaryGroupingSize
            let other = secondary > 0 ? secondary : last
            guard groups[0].count <= other, groups.last?.count == last,
                  groups.dropFirst().dropLast().allSatisfy({ $0.count == other }) else { return nil }
        }
        if parts.count == 1, groups.count == 2, [".", ","].contains(grouping) { return nil }
        if parts.count == 2, groups.count == 1, [".", ","].contains(decimal),
           parts[0].count <= 3, parts[0].first?.wholeNumberValue != 0, parts[1].count == 3 { return nil }
        func digits(_ input: String) -> String? {
            var result = ""
            for scalar in input.unicodeScalars {
                guard CharacterSet.decimalDigits.contains(scalar),
                      let n = Character(String(scalar)).wholeNumberValue else { return nil }
                result += String(n)
            }
            return result
        }
        guard let integer = digits(groups.joined()) else { return nil }
        var normalized = integer
        if parts.count == 2 {
            guard let fraction = digits(parts[1]) else { return nil }
            normalized += "." + fraction
        }
        guard let parsed = Double(normalized), parsed.isFinite else { return nil }
        return parsed
    }
}

private struct RecipeEditor: View {
    @EnvironmentObject private var store: PetStore
    @Environment(\.dismiss) private var dismiss
    let drink: Drink
    let saved: (Drink?) -> Void
    @State private var name: String
    @State private var ml: String
    @State private var abv: String
    @State private var price: String
    @State private var reset = false
    @State private var saveError: String?

    init(drink: Drink, saved: @escaping (Drink?) -> Void) {
        self.drink = drink
        self.saved = saved
        _name = State(initialValue: drink.title)
        _ml = State(initialValue: DecimalInput.text(drink.ml))
        _abv = State(initialValue: DecimalInput.text(drink.abv))
        _price = State(initialValue: DecimalInput.text(drink.price))
    }

    private var candidate: Drink? {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let amount = DecimalInput.number(ml), let percent = DecimalInput.number(abv),
              let cost = DecimalInput.number(price) else { return nil }
        let item = Drink(id: drink.id, name: label == drink.title ? drink.name : label,
                         ml: amount, abv: percent, price: cost)
        return item.valid ? item : nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L("杯型名称"), text: $name).accessibilityIdentifier("recipe.name")
                    DecimalInput(title: L("容量 (ml)"), value: $ml)
                    DecimalInput(title: L("度数 (%)"), value: $abv)
                    DecimalInput(title: L("单价"), value: $price)
                } footer: {
                    Text(L("容量 1–5000 ml，度数大于 0 且不超过 100%，单价可为 0。已记的杯数和用量不会变化。"))
                }
                if let candidate {
                    Section {
                        LabeledContent(L("单价"), value: DecimalInput.text(candidate.price))
                        LabeledContent(L("纯酒精"), value: L("%.1f 克", candidate.grams))
                    }
                }
                if store.data.recipes.contains(where: { $0.id == drink.id }) {
                    Button(Catalog.ids.contains(drink.id) ? L("恢复默认杯型") : L("删除杯型"), role: .destructive) { reset = true }
                }
            }
            .scrollContentBackground(.hidden).background(Color.cream)
            .navigationTitle(L("自定义杯型")).navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .top) {
                if candidate != nil || saveError != nil {
                    VStack(spacing: 6) {
                        if let saveError { Text(saveError).font(.footnote).foregroundStyle(Color.wineAccent) }
                        if let candidate {
                            let volume = DecimalInput.text(candidate.ml)
                            let strength = DecimalInput.text(candidate.abv)
                            LabeledContent(L("将保存的数值"), value: "\(volume) ml · \(strength)%")
                                .font(.subheadline.bold())
                        }
                    }
                    .padding(10).frame(maxWidth: .infinity).background(.regularMaterial)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("保存")) { if let candidate { save(candidate) } }
                        .disabled(candidate == nil).accessibilityIdentifier("recipe.save")
                }
            }
            .confirmationDialog(L("移除这个自定义杯型？"), isPresented: $reset, titleVisibility: .visible) {
                Button(L("移除"), role: .destructive) { save(nil) }
                Button(L("取消"), role: .cancel) {}
            }
        }
    }

    private func save(_ item: Drink?) {
        let ok = store.mutate(inline: true) { data in
            data.recipes.removeAll { $0.id == drink.id }
            if let item { data.recipes.insert(item, at: 0) }
            else if data.lastID == drink.id { data.lastID = nil }
        }
        if ok {
            saved(item ?? store.data.menu.first(where: { $0.id == drink.id }))
            dismiss()
        } else {
            saveError = store.inlineError
        }
    }
}
