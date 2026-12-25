import AppKit
import SwiftUI

enum Theme {
    static let accent = Color(hex: 0x3474F5)
    static let coral = Color(hex: 0xE0653F)
    static let teal = Color(hex: 0x0E9488)
    static let okDot = Color(hex: 0x1FAE7B)
    static let violet = Color(hex: 0x9E7CF3)
    static let blobA = accent
    static let blobB = teal
    static let blobC = coral
    static let textPrimary = adaptive(0x171A26, 0xF5F6F9)
    static let textMuted = adaptive(0x616678, 0xB7BDCD)
    static let textFaint = adaptive(0x777E91, 0x969FB3)
    static let canvas = adaptive(0xFAF9FB, 0x171B26)
    static let sidebar = adaptive(0xF0F0F5, 0x1D2230)
    static let card = adaptive(0xFFFFFF, 0x232938)
    static let stroke = adaptive(0xE4E5EC, 0x343C4D)
    static let accentSurface = adaptive(0xE7EEFF, 0x2A3A61)
    static let protectionSurface = adaptive(0xF0EDFD, 0x292941)

    static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: Double((hex >> 16) & 0xFF) / 255,
                           green: Double((hex >> 8) & 0xFF) / 255,
                           blue: Double(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

struct BackdropBlobs: View {
    var body: some View { Theme.canvas }
}

struct CleanCard<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        content
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.stroke, lineWidth: 1))
    }
}

struct CleanButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var prominent = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(prominent ? .white : Theme.textPrimary)
            .padding(.horizontal, 17)
            .padding(.vertical, 11)
            .background(prominent ? Theme.accent : Theme.sidebar, in: RoundedRectangle(cornerRadius: 10))
            .overlay { if !prominent { RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.stroke) } }
            .opacity(isEnabled ? (configuration.isPressed ? 0.78 : 1) : 0.42)
    }
}
