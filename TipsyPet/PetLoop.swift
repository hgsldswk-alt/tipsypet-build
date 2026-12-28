import UIKit

final class PetLoop: @unchecked Sendable {
    private struct Info: Decodable {
        let fps: Double
        let count: Int
        let bottom: [Double]
        let head: [[Double]]
        let rise: Double?
    }

    private let info: Info
    private let folder: URL
    private let name: String
    private let queue = DispatchQueue(label: "pet.loop", qos: .userInitiated)
    private let lock = NSLock()
    private var wanted = 0
    private var busy = false
    private var last: (index: Int, image: UIImage)?

    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 40 * 1024 * 1024
        return cache
    }()

    @MainActor private static var loaded: [String: PetLoop?] = [:]

    @MainActor static func named(_ key: String) -> PetLoop? {
        if let hit = loaded[key] { return hit }
        let loop = PetLoop(key: key)
        loaded[key] = loop
        return loop
    }

    init?(key: String, bundle: Bundle = .main) {
        guard let url = bundle.url(forResource: "frames", withExtension: "json", subdirectory: "Anim/\(key)"),
              let data = try? Data(contentsOf: url),
              let info = try? JSONDecoder().decode(Info.self, from: data),
              info.count > 1, info.fps > 0, info.bottom.count == info.count,
              info.head.count == info.count, info.head.allSatisfy({ $0.count == 3 }) else { return nil }
        self.info = info
        name = key
        folder = url.deletingLastPathComponent()
    }

    var frames: Int { info.count - 1 }

    var rise: CGFloat { CGFloat(info.rise ?? 0) }

    func index(at elapsed: TimeInterval) -> Int {
        guard elapsed.isFinite, elapsed > 0 else { return 0 }
        return Int((elapsed * info.fps).truncatingRemainder(dividingBy: Double(frames)))
    }

    func url(_ index: Int) -> URL {
        folder.appendingPathComponent(String(format: "%03d.webp", index))
    }

    func motion(_ index: Int) -> PetMotion {
        let row = info.head[index]
        return PetMotion(x: row[0], y: row[1], angle: row[2], lift: max(0, info.bottom[0] - info.bottom[index]))
    }

    func frame(_ index: Int) -> (index: Int, image: UIImage)? {
        let image = cached(index)
        lock.lock()
        if let image { last = (index, image) }
        let shown = last
        wanted = index
        let start = !busy
        busy = true
        lock.unlock()
        if start { queue.async { [self] in fill() } }
        return shown
    }

    private func cached(_ index: Int) -> UIImage? {
        Self.cache.object(forKey: "\(name)/\(index)" as NSString)
    }

    private func fill(ahead: Int = 10) {
        while true {
            lock.lock()
            let from = wanted
            lock.unlock()
            let missing = (0..<ahead).map { (from + $0) % frames }.first { cached($0) == nil }
            if let next = missing, let image = UIImage(contentsOfFile: url(next).path) {
                let ready = image.preparingForDisplay() ?? image
                let cost = ready.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
                Self.cache.setObject(ready, forKey: "\(name)/\(next)" as NSString, cost: cost)
                continue
            }
            lock.lock()
            if wanted == from {
                busy = false
                lock.unlock()
                return
            }
            lock.unlock()
        }
    }
}
