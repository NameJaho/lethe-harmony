import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject private var model: PushAppModel
    @State private var serverURL: String
    @State private var secret: String
    @State private var name: String
    @State private var testing = false
    @State private var copiedCode = ""
    @State private var connectionNotice: Notice?

    init(model: PushAppModel) {
        self.model = model
        _serverURL = State(initialValue: model.settings.serverURL)
        _secret = State(initialValue: model.settings.secret)
        _name = State(initialValue: model.settings.name)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                serverSection
                pairingSection
                devicesSection
                shortcutSection
                Button("退出 Lethe Push") { NSApp.terminate(nil) }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Theme.muted)
            }
        }
        .scrollIndicators(.automatic)
        .frame(maxHeight: 546)
        .onAppear { model.refreshLoginStatus() }
    }

    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("服务器").font(.headline)
            TextField("服务器地址", text: $serverURL, prompt: Text("http://192.168.1.10:8787"))
                .accessibilityLabel("服务器地址")
            SecureField("Channel Secret", text: $secret)
            TextField("设备名称", text: $name)
            HStack {
                Button("保存并连接", action: save)
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.pine)
                Button(testing ? "测试中" : "测试连接", action: test)
                    .disabled(testing)
            }
            if let connectionNotice { NoticeView(notice: connectionNotice) }
        }
        .lethePanel()
    }

    private var pairingSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("配对手机").font(.headline)
                Spacer()
                Button(model.pairingInProgress ? "生成中" : "生成 6 位配对码") {
                    Task { await model.createPairing() }
                }
                .disabled(!model.hasSettings || model.pairingInProgress)
            }
            if let pairing = model.pairing {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = max(0, Int(ceil((protocolDate(pairing.expiresAt) ?? context.date).timeIntervalSince(context.date))))
                    HStack {
                        Text(pairing.code)
                            .font(.system(size: 28, weight: .bold, design: .monospaced))
                            .tracking(3)
                            .foregroundStyle(seconds > 0 ? Theme.accent : Theme.muted)
                            .textSelection(.enabled)
                        Spacer()
                        Button(copiedCode == pairing.code ? "已复制" : "复制") {
                            if model.copy(pairing.code) { copiedCode = pairing.code }
                        }
                        .disabled(seconds == 0)
                    }
                    Text(seconds > 0 ? "在手机输入同一服务器地址和配对码 · 剩余 \(seconds / 60) 分 \(seconds % 60) 秒"
                         : "配对码已过期，请重新生成。")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let notice = model.pairingNotice { NoticeView(notice: notice) }
        }
        .lethePanel()
    }

    private var devicesSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("设备").font(.headline)
            ForEach(model.devices) { device in
                HStack {
                    Circle().fill(device.online ? Theme.accent : Theme.muted).frame(width: 6, height: 6)
                    Text(device.name).lineLimit(1)
                    Spacer()
                    Text("\(device.platform.label) · \(device.online ? "在线" : "离线")")
                        .foregroundStyle(Theme.muted)
                }
                .font(.caption)
            }
            if model.devices.isEmpty {
                Text("连接后显示已注册的设备。").font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .lethePanel()
    }

    private var shortcutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("全局快捷键", isOn: Binding(
                get: { model.settings.hotKeyEnabled },
                set: { model.setHotKey(enabled: $0, shortcut: model.settings.hotKey) }
            ))
            if model.settings.hotKeyEnabled {
                Picker("快捷键", selection: Binding(
                    get: { model.settings.hotKey },
                    set: { model.setHotKey(enabled: true, shortcut: $0) }
                )) {
                    ForEach(HotKeyShortcut.allCases) { key in Text(key.label).tag(key) }
                }
            }
            if let notice = model.hotKeyNotice { NoticeView(notice: notice) }
            Divider()
            Toggle("开机启动", isOn: Binding(get: { model.loginEnabled }, set: { model.setLogin($0) }))
            if let notice = model.loginNotice { NoticeView(notice: notice) }
        }
        .lethePanel()
    }

    private func save() {
        do {
            try model.save(serverURL: serverURL, secret: secret, name: name)
            connectionNotice = Notice(text: "已保存服务器设置")
        } catch {
            connectionNotice = Notice(text: error.localizedDescription, isError: true)
        }
    }

    private func test() {
        testing = true
        connectionNotice = nil
        Task {
            defer { testing = false }
            do {
                let health = try await model.test(serverURL: serverURL, secret: secret, name: name)
                connectionNotice = Notice(text: "连接成功 · \(health.onlineDevices) 台设备在线")
            } catch {
                connectionNotice = Notice(text: error.localizedDescription, isError: true)
            }
        }
    }
}
