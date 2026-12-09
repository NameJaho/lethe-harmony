import AppKit
import SwiftUI

enum Theme {
    static let pine = Color(rgb: 0x176F54)
    static let canvas = adaptive(0xF6F7F4, 0x141815)
    static let panel = adaptive(0xFFFFFF, 0x1D231F)
    static let ink = adaptive(0x1F251F, 0xEDF3ED)
    static let muted = adaptive(0x656D65, 0xAAB6AB)
    static let border = adaptive(0xD8DED4, 0x3A463C)
    static let accent = adaptive(0x176F54, 0x9BD7BF)
    static let softPine = adaptive(0xE6F3EE, 0x233F35)
    static let amber = adaptive(0x9B5D06, 0xF4C47A)
    static let softAmber = adaptive(0xFFF4DF, 0x3C2E19)
    static let danger = adaptive(0xA73737, 0xF0A5A5)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let contrast = appearance.bestMatch(from: [.darkAqua, .aqua])
            let value = contrast == .darkAqua ? dark : light
            return NSColor(srgbRed: Double((value >> 16) & 0xFF) / 255,
                           green: Double((value >> 8) & 0xFF) / 255,
                           blue: Double(value & 0xFF) / 255, alpha: 1)
        })
    }
}

private extension Color {
    init(rgb: UInt32) {
        self.init(red: Double((rgb >> 16) & 0xFF) / 255,
                  green: Double((rgb >> 8) & 0xFF) / 255,
                  blue: Double(rgb & 0xFF) / 255)
    }
}

extension View {
    func lethePanel() -> some View {
        padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border, lineWidth: 1))
    }
}

struct NoticeView: View {
    let notice: Notice

    var body: some View {
        Label(notice.text, systemImage: notice.isError ? "exclamationmark.circle" : "checkmark.circle")
            .font(.caption)
            .foregroundStyle(notice.isError ? Theme.danger : Theme.accent)
            .fixedSize(horizontal: false, vertical: true)
    }
}
