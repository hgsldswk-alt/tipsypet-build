import SwiftUI
import UIKit

struct PetMotion: Equatable {
    var x: CGFloat = 0
    var y: CGFloat = 0
    var angle: CGFloat = 0
    var lift: CGFloat = 0
    static let still = PetMotion()
}

struct PetContact: Equatable {
    var center: CGFloat
    var floor: CGFloat
    var width: CGFloat
    static let usual = PetContact(center: 0.5, floor: 0.92, width: 0.56)

    @MainActor private static var known: [String: PetContact] = [:]

    @MainActor static func of(_ image: UIImage, key: String) -> PetContact {
        if let hit = known[key] { return hit }
        let value = measure(image) ?? usual
        known[key] = value
        return value
    }

    static func measure(_ image: UIImage, grid n: Int = 100) -> PetContact? {
        guard let picture = image.cgImage,
              let context = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: n, height: n))
        return withExtendedLifetime(context) { scan(context, grid: n) }
    }

    private static func scan(_ context: CGContext, grid n: Int) -> PetContact? {
        guard let pixels = context.data?.bindMemory(to: UInt8.self, capacity: n * n * 4) else { return nil }
        let solid = { (x: Int, y: Int) -> Bool in pixels[(y * n + x) * 4 + 3] > 128 }
        guard let bottom = (0..<n).reversed().first(where: { y in (0..<n).contains { solid($0, y) } }) else { return nil }
        var left = n
        var right = -1
        for y in max(0, bottom - n / 12)...bottom {
            for x in 0..<n where solid(x, y) {
                left = min(left, x)
                right = max(right, x)
            }
        }
        return PetContact(center: CGFloat(left + right + 1) / CGFloat(2 * n),
                          floor: CGFloat(bottom + 1) / CGFloat(n),
                          width: CGFloat(right - left + 1) / CGFloat(n))
    }
}

struct PetShadow: View {
    let contact: PetContact
    let side: CGFloat
    var lift: CGFloat = 0

    var body: some View {
        let width = contact.width * side
        let near = max(0.55, 1 - lift * 6)
        let tone = Color(red: 0.10, green: 0.045, blue: 0.02)
        let x = contact.center * side
        let y = contact.floor * side
        ZStack {
            Ellipse().fill(tone.opacity(0.78 * near))
                .frame(width: width * 1.55 * near, height: width * 0.36 * near)
                .blur(radius: side * 0.034)
                .position(x: x + side * 0.035, y: y - side * 0.004)
            Ellipse().fill(tone.opacity(0.95 * near))
                .frame(width: width * 1.06 * near, height: width * 0.15 * near)
                .blur(radius: side * 0.012)
                .position(x: x + side * 0.008, y: y - side * 0.002)
        }
        .frame(width: side, height: side)
    }
}
