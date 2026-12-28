import SwiftUI
import UIKit

struct PetArt: View {
    let mood: PetMood
    let stage: Int
    let outfit: Int
    let cups: Int
    let animated: Bool
    let reaction: Int
    let levelUp: Int

    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var touched: TimeInterval?
    @State private var grew: TimeInterval?
    @State private var started = Date.timeIntervalSinceReferenceDate

    private var key: String { "pet_\(stage)_\(mood.rawValue)" }

    init(mood: PetMood, stage: Int, outfit: Int, cups: Int,
         animated: Bool = true, reaction: Int = 0, levelUp: Int = 0) {
        self.mood = mood
        self.stage = min(5, max(1, stage))
        self.outfit = outfit
        self.cups = cups
        self.animated = animated
        self.reaction = reaction
        self.levelUp = levelUp
    }

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            let pixels = side * displayScale
            if let photo = PetImage.load(key, pixels: pixels) {
                let anchor = PetAnchors.of(stage: stage, mood: mood)
                let item = PetOutfit(id: outfit, anchor: anchor, pixels: pixels)
                portrait(PetPortrait(photo: photo, item: item, anchor: anchor, side: side),
                         contact: PetContact.of(photo, key: key), side: side, fit: item?.fit ?? 1)
                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        #if !WIDGET_EXTENSION
        .onChange(of: key) { _, _ in started = Date.timeIntervalSinceReferenceDate }
        .onChange(of: reaction) { _, value in
            touched = value == 0 ? nil : Date.timeIntervalSinceReferenceDate
        }
        .onChange(of: levelUp) { _, value in
            grew = value == 0 ? nil : Date.timeIntervalSinceReferenceDate
        }
        #endif
        .accessibilityHidden(true)
    }

    @ViewBuilder private func portrait(_ pet: PetPortrait, contact: PetContact, side: CGFloat, fit: CGFloat) -> some View {
        #if WIDGET_EXTENSION
        pet.grounded(contact, side: side, fit: fit)
        #else
        if animated && !reduceMotion {
            let loop = PetLoop.named(key)
            let closed = loop == nil ? PetImage.load("blink_\(key)", pixels: side * displayScale) : nil
            TimelineView(.animation(minimumInterval: 1.0 / 60)) { tick in
                let now = tick.date.timeIntervalSinceReferenceDate
                let shown = loop?.frame(loop?.index(at: now - started) ?? 0)
                let motion = shown.flatMap { loop?.motion($0.index) } ?? .still
                let pose = PetPose(mood: mood, cups: cups, now: now, touched: touched,
                                   logged: reaction > 0, grew: grew, still: loop != nil)
                pet.showing(shown?.image, motion: motion, rise: loop?.rise ?? 0)
                    .blinking(closed, amount: PetPose.lids(at: now - started))
                    .moving(pose, resting: mood == .rest)
                    .grounded(contact, side: side, fit: fit, lift: motion.lift + pose.lift / 200)
            }
        } else {
            pet.grounded(contact, side: side, fit: fit)
        }
        #endif
    }
}

private extension View {
    func grounded(_ contact: PetContact, side: CGFloat, fit: CGFloat, lift: CGFloat = 0) -> some View {
        background {
            PetShadow(contact: contact, side: side, lift: lift)
                .scaleEffect(fit, anchor: UnitPoint(x: 0.5, y: 0.92))
        }
    }
}

private struct PetPortrait: View {
    var photo: UIImage
    let item: PetOutfit?
    let anchor: PetAnchor
    let side: CGFloat
    var motion = PetMotion.still
    var rise: CGFloat = 0
    var closed: UIImage?
    var closedAmount: CGFloat = 0
    private var feet: UnitPoint { UnitPoint(x: 0.5, y: 0.92) }
    private var neck: UnitPoint { UnitPoint(x: anchor.neck.x / 200, y: anchor.neck.y / 200) }

    var body: some View {
        ZStack {
            if let item, item.behind { worn(item) }
            Image(uiImage: photo).renderingMode(.original).resizable()
                .frame(width: side, height: side * (1 + rise))
                .offset(y: -side * rise / 2)
            if let closed, closedAmount > 0 {
                Image(uiImage: closed).renderingMode(.original).resizable().opacity(Double(closedAmount))
            }
            if let item, !item.behind { worn(item) }
        }
        .frame(width: side, height: side)
        .scaleEffect(item?.fit ?? 1, anchor: feet)
    }

    private func worn(_ item: PetOutfit) -> some View {
        item.layer(side: side)
            .rotationEffect(.radians(Double(motion.angle)), anchor: neck)
            .offset(x: motion.x * side, y: motion.y * side)
    }

    #if !WIDGET_EXTENSION
    func showing(_ frame: UIImage?, motion: PetMotion, rise: CGFloat) -> PetPortrait {
        var next = self
        if let frame {
            next.photo = frame
            next.motion = motion
            next.rise = rise
        }
        return next
    }

    func blinking(_ image: UIImage?, amount: CGFloat) -> PetPortrait {
        var next = self
        next.closed = image
        next.closedAmount = amount
        return next
    }

    func moving(_ pose: PetPose, resting: Bool) -> some View {
        self
            .scaleEffect(x: 1 + pose.pat * 0.025, y: pose.height, anchor: feet)
            .rotationEffect(.degrees(Double(pose.turn)), anchor: feet)
            .offset(y: -pose.lift * side / 200)
            .background {
                if resting {
                    let light = Color(red: 1, green: 0.94, blue: 0.65)
                    RadialGradient(colors: [light.opacity(0.5 + Double(pose.breath) * 0.12), .clear],
                                   center: .center, startRadius: side * 0.25, endRadius: side * 0.50)
                }
                if pose.upgrade < 1 {
                    Circle().stroke(Color.yellow.opacity(0.5), lineWidth: side * 0.055)
                        .overlay { Circle().stroke(.white, lineWidth: side * 0.015) }
                        .scaleEffect(0.48 + pose.upgrade * 0.45)
                        .opacity(Double(1 - pose.upgrade))
                }
            }
            .overlay {
                if pose.upgrade < 1 { confetti(pose.upgrade) }
            }
    }

    private func confetti(_ t: CGFloat) -> some View {
        Canvas { context, size in
            let unit = size.width / 200
            context.scaleBy(x: unit, y: unit)
            let colors: [Color] = [.orange, .mint, .yellow, .white, .pink]
            let piece = Path(roundedRect: CGRect(x: -1.9, y: -4, width: 3.8, height: 8), cornerRadius: 1)
            for i in 0..<24 {
                let index = CGFloat(i)
                let delay = CGFloat(i % 4) * 0.045
                let u = min(1, max(0, (t - delay) / (1 - delay)))
                let distance = CGFloat(i % 5) * 9 + 52
                let x = 100 + sin(index * 2.4) * (40 + 49 * u)
                let y = 116 - (distance + 24) * 4 * u * (1 - u) + 76 * u
                var particle = context
                particle.translateBy(x: x, y: y)
                particle.rotate(by: .degrees(Double(index * 41 + 540 * t)))
                particle.opacity = Double(sin(.pi * u))
                particle.fill(piece, with: .color(colors[i % colors.count]))
            }
        }
    }
    #endif
}

#if !WIDGET_EXTENSION
struct PetPose {
    let breath: CGFloat
    let pat: CGFloat
    let gulp: CGFloat
    let turn: CGFloat
    let lift: CGFloat
    let height: CGFloat
    let upgrade: CGFloat

    static func lids(at elapsed: TimeInterval) -> CGFloat {
        guard elapsed.isFinite, elapsed >= 0 else { return 0 }
        let distance = abs(elapsed.truncatingRemainder(dividingBy: 3.6) - 1.7)
        return CGFloat(min(1, max(0, (0.13 - distance) / 0.07)))
    }

    init(mood: PetMood, cups: Int, now: TimeInterval, touched: TimeInterval?, logged: Bool, grew: TimeInterval?,
         still: Bool = false) {
        let t = now.isFinite ? CGFloat(now.truncatingRemainder(dividingBy: 120)) : 0
        let elapsed = touched.map { CGFloat(now - $0) } ?? 1
        let tap: CGFloat = elapsed >= 0 && elapsed < 0.68 ? sin(.pi * elapsed / 0.68) : 0
        gulp = logged ? tap : 0
        pat = logged ? 0 : tap
        let growth = grew.map { CGFloat(now - $0) } ?? 2
        upgrade = growth.isFinite && growth >= 0 ? min(1, growth / 1.6) : 1
        breath = sin(t * .pi * 2 / 3)
        let sway = sin(t * .pi)
        var tilt: CGFloat = 0
        var rise: CGFloat = 0
        var stretch: CGFloat = 0
        switch mood {
        case .welcome:
            tilt = 2 * sway
            rise = 2 + 2 * cos(t * .pi / 2)
        case .sober:
            tilt = 0.75 * sin(t * .pi / 3)
        case .tipsy:
            tilt = (1.8 + 0.3 * CGFloat(min(4, max(0, cups)))) * sway
        case .drunk:
            tilt = -4 * sway
            rise = 2 * abs(sway)
        case .asleep:
            stretch = 0.01 * breath
        case .rest:
            stretch = 0.012 * (1 + cos(t * .pi / 2))
        case .hangover:
            tilt = 1.4 * sin(t * .pi / 2)
        }
        turn = (still ? 0 : tilt) + 3.5 * pat - 2 * gulp
        lift = (still ? 0 : rise) + 3 * pat + 4 * gulp
        height = 1 + (still ? 0 : 0.014 * breath + stretch) - 0.045 * pat + 0.02 * gulp
    }
}
#endif
