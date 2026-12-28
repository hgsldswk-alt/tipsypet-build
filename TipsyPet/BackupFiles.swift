import SwiftUI
import UniformTypeIdentifiers

private struct PendingImport: Identifiable {
    let id = UUID()
    let original: Disk.Original
    let preview: Transfers.Preview
    let merge: Bool
    let timeZone: TimeZone
}

struct BackupView: View {
    @EnvironmentObject private var store: PetStore
    @State private var names: [String] = []
    @State private var copies: [Disk.Rollback] = []
    @State private var exporting = false
    @State private var importing = false
    @State private var file: PetFile?
    @State private var format = UTType.json
    @State private var busy = false
    @State private var pending: PendingImport?
    @State private var feedback: String?

    var body: some View {
        List {
            Section {
                Button { export(csv: false) } label: {
                    Label(L("导出完整备份"), systemImage: "square.and.arrow.up")
                }.disabled(store.failedRead)
                Button { export(csv: true) } label: {
                    Label(L("导出 CSV"), systemImage: "tablecells")
                }.disabled(store.failedRead)
                Button { importing = true } label: {
                    Label(L("导入备份或 CSV"), systemImage: "square.and.arrow.down")
                }
            } footer: {
                Text(L("完整备份包含记录、杯型、体调、聚会、装扮和设置。CSV 仅合并记录、休肝日和体调。文件可能包含私人信息，请妥善保管。"))
            }
            Section {
                if names.isEmpty { Text(L("还没有本机备份")).foregroundStyle(.secondary) }
                ForEach(names, id: \.self) { name in
                    Button { read(snapshot: name) } label: {
                        Label(String(name.dropLast(5)), systemImage: "clock.arrow.circlepath")
                    }
                }
            } header: { Text(L("本机备份")) } footer: {
                Text(L("每天自动备份，保留最近 7 份。系统未安排后台运行时，会在下次使用时备份。换机前请导出完整备份。"))
            }
            Section {
                if copies.isEmpty { Text(L("还没有恢复前副本")).foregroundStyle(.secondary) }
                ForEach(copies) { copy in
                    Button { read(snapshot: copy.id) } label: {
                        Label(copy.date.formatted(date: .abbreviated, time: .standard) + " · #" + String(copy.sequence),
                              systemImage: "arrow.uturn.backward.circle")
                    }
                }
            } header: { Text(L("恢复前副本")) } footer: {
                Text(L("恢复或合并前单独保存，保留最近 3 份。"))
            }
        }
        .scrollContentBackground(.hidden).background(Color.cream)
        .safeAreaInset(edge: .bottom) {
            if let feedback { Text(feedback).font(.footnote).padding().background(.regularMaterial) }
        }
        .navigationTitle(L("备份与迁移")).navigationBarTitleDisplayMode(.inline)
        .disabled(busy).overlay { if busy { ProgressView() } }
        .onAppear { reload() }
        .fileExporter(isPresented: $exporting, document: file, contentType: format,
                      defaultFilename: "TipsyPet-" + Day.key(store.now)) { result in
            if case .failure(let error) = result { feedback = error.localizedDescription }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .commaSeparatedText]) { result in
            switch result {
            case .success(let url): read(url: url)
            case .failure(let error): feedback = error.localizedDescription
            }
        }
        .sheet(item: $pending) { request in
            ImportReview(request: request, now: store.now) { value in restore(value, from: request) }
        }
    }

    private func reload() {
        guard store.demo == nil else { return }
        do {
            let disk = try Disk.shared()
            names = try disk.snapshotNames()
            copies = try disk.rollbackCopies()
        } catch { feedback = error.localizedDescription }
    }

    private func export(csv: Bool) {
        busy = true
        let current = store.rawData
        let local = store.demo == nil
        Task {
            defer { busy = false }
            do {
                let bytes = try await Task.detached(priority: .userInitiated) {
                    let value: PetData
                    if local { value = try Disk.read() } else { value = current }
                    if csv { return Transfers.csv(value) }
                    return try JSONEncoder().encode(value)
                }.value
                file = PetFile(bytes)
                format = csv ? .commaSeparatedText : .json
                exporting = true
            } catch { feedback = error.localizedDescription }
        }
    }

    private func read(snapshot: String? = nil, url: URL? = nil) {
        let current = store.rawData
        let local = store.demo == nil
        let merge = url?.pathExtension.lowercased() == "csv"
        feedback = nil
        busy = true
        Task {
            defer { busy = false }
            do {
                pending = try await Task.detached(priority: .userInitiated) { () throws -> PendingImport in
                    let zone = Day.calendar.timeZone
                    let original: Disk.Original = local ? (try Disk.shared().original()) : .missing
                    let preview: Transfers.Preview
                    if let url {
                        let base = local && merge ? (try original.value()) : current
                        preview = try Transfers.read(url, into: base)
                    } else if let snapshot {
                        preview = Transfers.Preview(value: try Disk.shared().snapshotData(snapshot))
                    } else { throw PetFailure.invalid }
                    return PendingImport(original: original, preview: preview, merge: merge, timeZone: zone)
                }.value
            } catch { feedback = error.localizedDescription }
        }
    }

    private func restore(_ value: PetData, from request: PendingImport) {
        do {
            guard request.timeZone == Day.calendar.timeZone else { throw PetFailure.conflict }
            try store.restore(value, expected: request.original, merge: request.merge)
            feedback = L("已恢复资料")
        } catch { feedback = error.localizedDescription }
        pending = nil
        reload()
    }
}

private struct ImportReview: View {
    @Environment(\.dismiss) private var dismiss
    let request: PendingImport
    let now: Date
    let commit: (PetData) -> Void
    @State private var overwrite = false

    private var value: PetData {
        if overwrite, let replacement = request.preview.overwrite { return replacement }
        return request.preview.value
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(L("导入后：%@，%@。", cupsText(value.entries.count), restText(value.restDays.count)))
                    if case .damaged = request.original {
                        Text(L("本机文件无法解析，替换前会原样另存。")).foregroundStyle(Color.amber)
                    }
                    if !request.merge {
                        ForEach((value.parties + value.parkedParties).filter { $0.end == nil }) { party in
                            Text(L("聚会开始于 %@。恢复后默认暂停，可在聚会页决定是否继续。",
                                   party.start.formatted(date: .abbreviated, time: .shortened)))
                        }
                    }
                }
                if !request.preview.conflicts.isEmpty {
                    Section {
                        ForEach(request.preview.conflicts.indices, id: \.self) { index in
                            Text(request.preview.conflicts[index]).font(.footnote)
                        }
                        if request.preview.overwrite != nil {
                            Toggle(L("用 CSV 覆盖冲突项"), isOn: $overwrite).tint(Color.mistBlue)
                        }
                    } header: { Text(L("与本机记录冲突")) } footer: {
                        Text(L("默认保留本机数据。覆盖会替换冲突项，并移除与 CSV 冲突的本机休肝章或饮酒记录。"))
                    }
                }
                if let future = value.futureSummary(at: now) {
                    Section { Text(future) } header: { Text(L("未来数据和暂停的聚会")) }
                }
                Section {
                    Button(actionTitle, role: .destructive) { commit(value) }
                }
            }
            .scrollContentBackground(.hidden).background(Color.cream)
            .navigationTitle(request.merge ? L("合并 CSV 记录？") : L("替换当前全部资料？"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("取消")) { dismiss() } }
            }
        }
    }

    private var actionTitle: String {
        if !request.merge { return L("恢复") }
        return overwrite ? L("合并并覆盖冲突项") : L("合并")
    }
}
