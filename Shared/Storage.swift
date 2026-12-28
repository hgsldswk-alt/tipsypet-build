import Darwin
import Foundation

enum PetFailure: LocalizedError {
    case container, invalid, unavailable, conflict, missing, unreadable, damaged

    var errorDescription: String? {
        switch self {
        case .container: return L("无法访问共享目录，请检查应用组配置。")
        case .invalid: return L("资料不完整或格式不符，原数据未改动。")
        case .unavailable: return L("读写失败，请检查空间或从备份恢复。")
        case .conflict: return L("记录已变化，请重新确认。")
        case .missing: return L("记录已不存在。")
        case .unreadable: return L("无法读取本机文件，已停止操作。请确认文件可访问后再试。")
        case .damaged: return L("本机文件无法解析。请从完整备份恢复，恢复前会原样保存现有文件。")
        }
    }
}

extension Drink {
    var valid: Bool {
        !id.isEmpty && id.count <= 128 && !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && name.count <= 80 && (1...5000).contains(ml) && (0.01...100).contains(abv)
            && (0...1_000_000).contains(price)
    }
}

extension PetData {
    func validate() throws {
        let s = settings
        let calendar = Day.keyCalendar
        var checked = Set<String>()
        func validDay(_ key: String) -> Bool {
            !checked.insert(key).inserted || Day.date(key, calendar: calendar) != nil
        }
        func validDate(_ date: Date) -> Bool {
            date.timeIntervalSince1970.isFinite && (-2_208_988_800...253_402_300_799).contains(date.timeIntervalSince1970)
        }
        guard version == 1, Growth.outfits.indices.contains(outfit), Growth.rooms.indices.contains(room),
              (0...7).contains(s.weeklyRest), (1...500).contains(s.limit), (0...1_000_000).contains(s.unitPrice),
              (0...2).contains(s.sex), (0...2).contains(s.appearance), (5...180).contains(s.waterMinutes),
              (0...23).contains(s.restHour), (0...23).contains(s.morningHour),
              (0...59).contains(s.restMinute), (0...59).contains(s.morningMinute),
              s.weight.map({ (20...500).contains($0) }) ?? true,
              Set(entries.map(\.id)).count == entries.count,
              Set(recipes.map(\.id)).count == recipes.count, recipes.allSatisfy({ $0.valid }),
              entries.allSatisfy({ $0.drink.valid && validDate($0.date) && validDay($0.recordedDay) }),
              restDays.allSatisfy(validDay),
              checkIns.allSatisfy({ validDay($0.key) && (0...3).contains($0.value.feeling) && $0.value.note.count <= 10000 }),
              Set((parties + parkedParties).map(\.id)).count == parties.count + parkedParties.count
        else { throw PetFailure.invalid }
        for party in parties + parkedParties {
            guard validDate(party.start), party.end.map({ validDate($0) && $0 >= party.start }) ?? true,
                  !party.paused || party.end != nil,
                  party.lastWater.map({ $0 >= party.start && $0 <= (party.end ?? .distantFuture) && validDate($0) }) ?? true
            else { throw PetFailure.invalid }
            var cursor = party.start
            for interval in party.pauses {
                guard validDate(interval.start), validDate(interval.end), interval.duration >= 0,
                      interval.start >= cursor, interval.end <= (party.end ?? .distantFuture)
                else { throw PetFailure.invalid }
                cursor = interval.end
            }
        }
        for (previous, next) in zip(parties, parties.dropFirst()) {
            guard let end = previous.end, end < next.start else { throw PetFailure.invalid }
        }
    }
}

struct Disk {
    static let group = "group.com.hgsldswk.tipsypet"
    let root: URL

    init(root: URL) { self.root = root }

    static func shared() throws -> Self {
        guard let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        else { throw PetFailure.container }
        return Self(root: url.appendingPathComponent("TipsyPet", isDirectory: true))
    }

    static func read() throws -> PetData { try shared().load() }

    @discardableResult
    static func update(_ change: (inout PetData) throws -> Void) throws -> PetData {
        try shared().write(change)
    }

    private var file: URL { root.appendingPathComponent("records.json") }
    private var backups: URL { root.appendingPathComponent("Backups", isDirectory: true) }
    private let files = FileManager.default

    private func locked<T>(_ action: () throws -> T) throws -> T {
        try files.createDirectory(at: backups, withIntermediateDirectories: true,
                                  attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        let fd = open(root.appendingPathComponent("records.lock").path, O_CREAT | O_RDWR, mode_t(S_IRUSR | S_IWUSR))
        guard fd >= 0 else { throw PetFailure.unavailable }
        defer { close(fd) }
        guard flock(fd, LOCK_EX) == 0 else { throw PetFailure.unavailable }
        defer { flock(fd, LOCK_UN) }
        return try action()
    }

    static func decode(_ bytes: Data) throws -> PetData {
        guard let value = try? JSONDecoder().decode(PetData.self, from: bytes) else { throw PetFailure.invalid }
        try value.validate()
        return value
    }

    enum Original {
        case missing, valid(Data, PetData), damaged(Data)

        var bytes: Data? {
            switch self {
            case .missing: return nil
            case .valid(let data, _), .damaged(let data): return data
            }
        }

        func value() throws -> PetData {
            switch self {
            case .missing: return PetData()
            case .valid(_, let value): return value
            case .damaged: throw PetFailure.damaged
            }
        }
    }

    private func currentBytes() throws -> Data? {
        do { return try Data(contentsOf: file) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        } catch { throw PetFailure.unreadable }
    }

    private func current() throws -> Original {
        guard let bytes = try currentBytes() else { return .missing }
        do { return .valid(bytes, try Self.decode(bytes)) }
        catch PetFailure.invalid { return .damaged(bytes) }
    }

    func original() throws -> Original { try locked { try current() } }
    func load() throws -> PetData { try original().value() }

    @discardableResult
    func write(now: Date = Date(), _ change: (inout PetData) throws -> Void) throws -> PetData {
        try locked {
            let original = try current()
            let before = try original.value()
            var value = before
            try change(&value)
            guard value != before else { return value }
            try value.validate()
            if let bytes = original.bytes { try saveDaily(bytes, now: now) }
            let encoded = try JSONEncoder().encode(value)
            try save(encoded, to: file)
            if original.bytes == nil { try? saveDaily(encoded, now: now) }
            return value
        }
    }

    private func save(_ bytes: Data, to url: URL) throws {
        try bytes.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func restore(_ imported: PetData, expected: Original, now: Date = Date()) throws -> PetData {
        try imported.validate()
        let replacement = try JSONEncoder().encode(imported)
        return try locked {
            guard try currentBytes() == expected.bytes else { throw PetFailure.conflict }
            if case .valid(_, let before) = expected, before == imported { return before }
            if let bytes = expected.bytes {
                let stamp = Int64(now.timeIntervalSince1970 * 1_000)
                let suffix = "\(stamp)_\(UUID().uuidString).json"
                let target: URL
                if case .damaged = expected {
                    let folder = root.appendingPathComponent("Damaged", isDirectory: true)
                    try files.createDirectory(at: folder, withIntermediateDirectories: true)
                    target = folder.appendingPathComponent(suffix)
                } else {
                    let last = try rollbacks().first?.sequence ?? 0
                    guard last < Int.max else { throw PetFailure.unavailable }
                    target = backups.appendingPathComponent("before_\(last + 1)_" + suffix)
                }
                try save(bytes, to: target)
                guard try Data(contentsOf: target) == bytes else { throw PetFailure.unavailable }
                guard try currentBytes() == bytes else { throw PetFailure.conflict }
            }
            try save(replacement, to: file)
            if let copies = try? rollbacks() {
                for old in copies.dropFirst(3) { try? files.removeItem(at: backups.appendingPathComponent(old.id)) }
            }
            return imported
        }
    }

    func snapshot(now: Date = Date()) throws {
        try locked {
            let original = try current()
            guard let bytes = original.bytes else { return }
            _ = try original.value()
            try saveDaily(bytes, now: now)
        }
    }

    private func saveDaily(_ bytes: Data, now: Date) throws {
        let url = backups.appendingPathComponent(Day.key(now) + ".json")
        guard !files.fileExists(atPath: url.path) else { return }
        try save(bytes, to: url)
        for old in try names().dropFirst(7) { try files.removeItem(at: backups.appendingPathComponent(old)) }
    }

    private func names() throws -> [String] {
        try files.contentsOfDirectory(atPath: backups.path)
            .filter { $0.hasSuffix(".json") && Day.date(String($0.dropLast(5)), calendar: Day.keyCalendar) != nil }.sorted(by: >)
    }

    func snapshotNames() throws -> [String] { try locked { try names() } }

    struct Rollback: Identifiable {
        let id: String
        let sequence: Int
        let date: Date

        init?(_ name: String) {
            let parts = name.dropLast(5).split(separator: "_")
            guard name.hasSuffix(".json"), parts.count == 4, parts[0] == "before",
                  let number = Int(parts[1]), number > 0, let stamp = Int64(parts[2]),
                  UUID(uuidString: String(parts[3])) != nil else { return nil }
            id = name
            sequence = number
            date = Date(timeIntervalSince1970: Double(stamp) / 1_000)
        }
    }

    private func rollbacks() throws -> [Rollback] {
        try files.contentsOfDirectory(atPath: backups.path).compactMap(Rollback.init)
            .sorted { $0.sequence > $1.sequence }
    }

    func rollbackCopies() throws -> [Rollback] { try locked { try rollbacks() } }

    func snapshotData(_ name: String) throws -> PetData {
        try locked {
            guard try names().contains(name) || rollbacks().contains(where: { $0.id == name })
            else { throw PetFailure.invalid }
            return try Self.decode(Data(contentsOf: backups.appendingPathComponent(name)))
        }
    }
}
