import SwiftUI
import UIKit

struct PetOutfit {
    let image: UIImage
    let behind: Bool
    let center: CGPoint
    let size: CGSize
    let angle: CGFloat
    let fit: CGFloat

    init?(id: Int, anchor: PetAnchor, pixels: CGFloat) {
        guard id > 0, Growth.outfits.indices.contains(id) else { return nil }
        let head = anchor.head
        let tilt = atan2(anchor.top.x - anchor.eyes.x, anchor.eyes.y - anchor.top.y)
        let pin: CGPoint
        let width: CGFloat
        var dx: CGFloat = 0
        var dy: CGFloat = 0
        var fraction: CGFloat = 0.5
        var turn = tilt
        var back = false
        switch id {
        case 1, 3, 13:
            pin = anchor.top
            width = head * (id == 1 ? 0.39 : 0.29)
            dx = head * 0.32
            dy = head * 0.14
            turn += 0.16
        case 7, 15:
            pin = anchor.eyes
            width = head * 0.75
        case 2, 5, 9, 12:
            pin = anchor.neck
            turn *= 0.45
            let drop = max(24, 192 - pin.y)
            switch id {
            case 2:
                width = min(head * 0.50, drop)
                fraction = 0.23
            case 5:
                width = min(head * 0.40, drop * 0.84)
                fraction = 0.14
            case 9:
                width = head * 0.37
                fraction = 0.34
            default:
                width = min(head * 0.53, drop * 1.2)
                fraction = 0.29
            }
        case 19:
            pin = anchor.neck
            width = min(184, head * 1.72)
            turn = 0
            back = true
        case 6, 10, 17:
            pin = anchor.top
            width = head * (id == 10 ? 0.96 : 1.14)
            fraction = id == 6 ? 0.46 : 0.38
            dy = -head * 0.04
            back = true
        case 4, 8, 11, 14, 16, 18, 20:
            pin = anchor.top
            width = head * 0.9
            fraction = 1
            dy = head * 0.13
            if id == 18 { dx = head * 0.12 }
        default:
            return nil
        }
        let edge = pixels * min(1, width * 1.65 / 200)
        guard let photo = PetImage.load("outfit_\(id)", pixels: edge) else { return nil }
        image = photo
        behind = back
        angle = turn
        let height = width * photo.size.height / photo.size.width
        size = CGSize(width: width, height: height)
        dy += (0.5 - fraction) * height
        let c = cos(turn), s = sin(turn)
        let x = pin.x + c * dx - s * dy
        let y = pin.y + s * dx + c * dy
        center = CGPoint(x: x, y: y)

        let rx = (abs(c) * width + abs(s) * height) / 2
        let ry = (abs(s) * width + abs(c) * height) / 2
        let horizontal = 96 / max(96, abs(x - 100) + rx)
        let above = 172 / max(172, 184 - y + ry)
        let below = 14 / max(14, y + ry - 184)
        fit = min(horizontal, above, below)
    }

    @MainActor func layer(side: CGFloat) -> some View {
        let unit = side / 200
        return Image(uiImage: image)
            .renderingMode(.original)
            .resizable()
            .frame(width: size.width * unit, height: size.height * unit)
            .rotationEffect(.radians(Double(angle)))
            .position(x: center.x * unit, y: center.y * unit)
    }
}
