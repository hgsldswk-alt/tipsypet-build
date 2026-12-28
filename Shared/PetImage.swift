import UIKit

enum PetImage {
    private static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        #if WIDGET_EXTENSION
        cache.totalCostLimit = 2 * 1024 * 1024
        #else
        cache.totalCostLimit = 12 * 1024 * 1024
        #endif
        return cache
    }()

    static func load(_ name: String, pixels: CGFloat) -> UIImage? {
        guard pixels.isFinite, pixels > 0 else { return nil }
        #if WIDGET_EXTENSION
        let limit: CGFloat = 320
        #else
        let limit: CGFloat = 1200
        #endif
        let edge = min(limit, ceil(pixels / 16) * 16)
        let key = "\(name):\(Int(edge))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let original = UIImage(named: name) else { return nil }
        let longest = max(original.size.width, original.size.height)
        guard longest * original.scale > edge else { return original }
        let ratio = edge / longest
        let size = CGSize(width: max(1, (original.size.width * ratio).rounded()),
                          height: max(1, (original.size.height * ratio).rounded()))
        let image: UIImage
        if let thumbnail = original.preparingThumbnail(of: size),
           max(thumbnail.size.width, thumbnail.size.height) * thumbnail.scale <= edge + 1 {
            image = thumbnail
        } else {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = false
            image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                original.draw(in: CGRect(origin: .zero, size: size))
            }
        }
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? Int(edge * edge) * 4
        cache.setObject(image, forKey: key, cost: cost)
        return image
    }
}
