import AppKit
import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var model: PushAppModel
    @State private var settingsVisible = false
    @State private var composerFocus = UUID()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if settingsVisible {
                SettingsView(model: model)
            } else {
                if !model.hasSettings {
                    Button {
                        settingsVisible = true
                    } label: {
                        Label("先连接服务器，再发送消息", systemImage: "link")
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accent)
                    .lethePanel()
                }
                ComposerView(model: model, focusRequest: composerFocus)
                HistoryListView(model: model)
            }
        }
        .padding(12)
        .frame(width: 380)
        .foregroundStyle(Theme.ink)
        .background(Theme.canvas)
        .onAppear {
            composerFocus = UUID()
            if !model.hasSettings { settingsVisible = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
            if let window = notification.object as? NSWindow, window.className.contains("MenuBarExtraWindow") {
                composerFocus = UUID()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: "paperplane.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Theme.pine, in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Lethe Push").font(.headline)
                HStack(spacing: 5) {
                    Circle()
                        .fill(model.connection == .online ? Theme.accent : Theme.muted)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                    Text(model.connection.label)
                    Text("·")
                    Text(model.onlinePhoneCount > 0 ? "\(model.onlinePhoneCount) 台鸿蒙手机在线" : "\(model.onlineOtherCount) 台其他设备在线")
                }
                .font(.caption)
                .foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 4)
            Button {
                settingsVisible = true
                Task { await model.createPairing() }
            } label: {
                Image(systemName: "number.square")
            }
            .help("生成 6 位配对码")
            .accessibilityLabel("生成 6 位配对码")
            Button {
                settingsVisible.toggle()
                if !settingsVisible { composerFocus = UUID() }
            } label: {
                Image(systemName: settingsVisible ? "arrow.left" : "gearshape")
            }
            .help(settingsVisible ? "返回发送面板" : "设置")
            .accessibilityLabel(settingsVisible ? "返回发送面板" : "设置")
        }
        .buttonStyle(.bordered)
    }
}
