import SwiftUI
import UIKit

func L(_ key: String, _ args: CVarArg...) -> String {
    let value = NSLocalizedString(key, comment: "")
    return args.isEmpty ? value : String(format: value, locale: Locale.current, arguments: args)
}

func cupsText(_ count: Int) -> String { count == 1 ? L("1 杯") : L("%d 杯", count) }
func daysText(_ count: Int) -> String { count == 1 ? L("1 天") : L("%d 天", count) }
func restText(_ count: Int) -> String { count == 1 ? L("休肝 1 天") : L("休肝 %d 天", count) }

extension Color {
    private static func pair(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    static let cream = Color("PetCanvasBackground")
    static let paper = pair(0xFFFFFF, 0x352A29)
    static let cocoa = pair(0x440800, 0xFFF2E4)
    static let warmGray = pair(0x89786F, 0xCFBFB5)
    static let wineAccent = Color("AccentColor")
    static let amber = pair(0x94511A, 0xFFC184)
    static let blueInk = pair(0x4A6798, 0xB0C9F5)
    static let wineButton = pair(0x440800, 0x822F23)
    static let mistBlue = pair(0x6885B5, 0x5777A9)
    static let candlelight = Color(red: 249 / 255, green: 240 / 255, blue: 190 / 255)
}

extension View {
    func petSurface(radius: CGFloat = 20) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color.paper)
                .shadow(color: Color(red: 0.28, green: 0.15, blue: 0.07).opacity(0.09), radius: 10, y: 4)
        }
    }

    func petCard() -> some View {
        padding(16).petSurface()
    }

    func petButton(_ tint: Color = .wineButton) -> some View {
        font(.headline.bold()).foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(tint, in: Capsule())
            .contentShape(Capsule())
    }
}
