import AppKit
import SwiftUI

enum Theme {
    static let pine = Color(rgb: 0x176F54)
    static let pineLight = Color(rgb: 0x22916E)
    static let pineDeep = Color(rgb: 0x0F553F)
    static let canvas = adaptive(0xF2F5F2, 0x111613)
    static let canvasGlow = adaptive(0xDCEFE6, 0x1A3329)
    static let panel = adaptive(0xFFFFFF, 0x1A221D)
    static let field = adaptive(0xF6F8F6, 0x131916)
    static let ink = adaptive(0x18201A, 0xEDF4EE)
    static let muted = adaptive(0x647067, 0x99A89D)
    static let border = adaptive(0xE1E8E2, 0x2A362E)
    static let accent = adaptive(0x156B50, 0x8CD6BA)
    static let softPine = adaptive(0xE4F3EC, 0x1F3930)
    static let amber = adaptive(0x9B5D06, 0xF4C47A)
    static let softAmber = adaptive(0xFFF4DF, 0x3C2E19)
    static let danger = adaptive(0xB83B3B, 0xF09595)
    static let shadow = adaptive(0x16281E, 0x000000).opacity(0.10)

    static let pineGradient = LinearGradient(
        colors: [pineLight, pineDeep],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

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

struct PrimaryPillButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Theme.pineGradient, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .shadow(color: Theme.pine.opacity(isEnabled ? 0.28 : 0), radius: 6, y: 2)
            .opacity(isEnabled ? (configuration.isPressed ? 0.88 : 1.0) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SecondaryPillButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
            .opacity(isEnabled ? (configuration.isPressed ? 0.78 : 1.0) : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct HeaderIconButtonStyle: ButtonStyle {
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(active ? Theme.accent : Theme.ink)
            .frame(height: 30)
            .padding(.horizontal, 10)
            .background(active ? Theme.softPine : Theme.panel, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(active ? Theme.accent.opacity(0.35) : Theme.border, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.95 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension View {
    func lethePanel(padding amount: CGFloat = 13) -> some View {
        self.padding(amount)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
            .shadow(color: Theme.shadow, radius: 10, y: 4)
    }

    func letheField() -> some View {
        self.textFieldStyle(.plain)
            .font(.system(size: 13))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
    }
}

struct NoticeView: View {
    let notice: Notice

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: notice.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                .font(.system(size: 12))
            Text(notice.text)
                .font(.system(size: 12, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(notice.isError ? Theme.danger : Theme.accent)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((notice.isError ? Theme.danger.opacity(0.1) : Theme.softPine),
                    in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
