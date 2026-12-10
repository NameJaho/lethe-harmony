import AppKit
import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var model: PushAppModel
    @State private var settingsVisible = false
    @State private var composerFocus = UUID()
    @State private var pulse = false

    var body: some View {
        ZStack(alignment: .top) {
            Theme.canvas

            LinearGradient(
                colors: [Theme.canvasGlow, Theme.canvas],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 150)

            VStack(alignment: .leading, spacing: 12) {
                header

                if settingsVisible {
                    SettingsView(model: model, onSaved: {
                        withAnimation(.easeOut(duration: 0.18)) {
                            settingsVisible = false
                        }
                        composerFocus = UUID()
                    })
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        if !model.hasSettings {
                            setupBanner
                        }
                        ComposerView(model: model, focusRequest: composerFocus)
                        HistoryListView(model: model)
                    }
                    .transition(.opacity)
                }

                footer
            }
            .padding(14)
        }
        .frame(width: 404)
        .foregroundStyle(Theme.ink)
        .onAppear {
            activateWindow()
            composerFocus = UUID()
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
            if let window = notification.object as? NSWindow, window.className.contains("MenuBarExtraWindow") {
                composerFocus = UUID()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "paperplane.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Theme.pineGradient, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .shadow(color: Theme.pine.opacity(0.32), radius: 6, y: 2)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("Lethe Push")
                    .font(.system(size: 15, weight: .bold))
                HStack(spacing: 6) {
                    ZStack {
                        if model.connection == .online {
                            Circle()
                                .fill(Theme.pineLight)
                                .frame(width: 10, height: 10)
                                .scaleEffect(pulse ? 1.55 : 0.9)
                                .opacity(pulse ? 0.12 : 0.5)
                        }
                        Circle()
                            .fill(model.connection == .online ? Theme.pineLight : Theme.muted)
                            .frame(width: 6.5, height: 6.5)
                    }
                    .frame(width: 10, height: 10)

                    Text(statusText)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(model.connection == .online ? Theme.accent : Theme.muted)
                }
            }

            Spacer(minLength: 4)

            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    settingsVisible = true
                }
                Task { await model.createPairing() }
            } label: {
                Image(systemName: "qrcode")
            }
            .buttonStyle(HeaderIconButtonStyle())
            .help("生成 6 位配对码")
            .accessibilityLabel("生成 6 位配对码")

            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    settingsVisible.toggle()
                }
                if !settingsVisible { composerFocus = UUID() }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: settingsVisible ? "chevron.left" : "gearshape")
                    Text(settingsVisible ? "返回" : "配置")
                }
            }
            .buttonStyle(HeaderIconButtonStyle(active: settingsVisible))
            .help(settingsVisible ? "返回发送面板" : "配置服务器与设备")
        }
    }

    private var setupBanner: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("尚未配置服务器")
                    .font(.system(size: 13, weight: .semibold))
                Text("点击右侧填写线上地址与 Channel Secret")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.muted)
            }
            Spacer()
            Button("去配置") {
                withAnimation(.easeOut(duration: 0.18)) { settingsVisible = true }
            }
            .buttonStyle(PrimaryPillButtonStyle())
        }
        .padding(12)
        .background(Theme.softPine, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Text(model.settings.hotKeyEnabled ? "\(model.settings.hotKey.label) 快速唤起" : "快捷键已关闭")
                .font(.system(size: 11))
                .foregroundStyle(Theme.muted)
            Spacer()
            Button {
                NSApp.terminate(nil)
            } label: {
                Text("退出")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.muted)
            }
            .buttonStyle(.plain)
            .help("退出 Lethe Push")
        }
        .padding(.horizontal, 2)
    }

    private var statusText: String {
        if !model.hasSettings { return "未配置" }
        if model.connection == .online {
            if model.onlinePhoneCount > 0 { return "在线 · \(model.onlinePhoneCount) 台鸿蒙手机" }
            if model.onlineOtherCount > 0 { return "在线 · \(model.onlineOtherCount) 台其他设备" }
            return "实时在线"
        }
        return model.connection.label
    }

    private func activateWindow() {
        NSApp.activate(ignoringOtherApps: true)
    }
}
