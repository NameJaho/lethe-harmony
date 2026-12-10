import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject private var model: PushAppModel
    private let onSaved: () -> Void
    @State private var serverURL: String
    @State private var secret: String
    @State private var name: String
    @State private var testing = false
    @State private var copiedCode = ""
    @State private var connectionNotice: Notice?

    init(model: PushAppModel, onSaved: @escaping () -> Void = {}) {
        self.model = model
        self.onSaved = onSaved
        _serverURL = State(initialValue: model.settings.serverURL)
        _secret = State(initialValue: model.settings.secret)
        _name = State(initialValue: model.settings.name)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                serverSection
                pairingSection
                devicesSection
                shortcutSection
            }
            .padding(.vertical, 1)
        }
        .scrollIndicators(.automatic)
        .frame(height: 440)
        .onAppear { model.refreshLoginStatus() }
    }

    private var serverSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("服务器连接").font(.system(size: 13.5, weight: .bold))
            VStack(alignment: .leading, spacing: 4) {
                Text("服务器地址").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.muted)
                TextField("https://你的域名/push", text: $serverURL)
                    .letheField()
                    .accessibilityLabel("服务器地址")
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Channel Secret").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.muted)
                SecureField("粘贴服务端密钥", text: $secret)
                    .letheField()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("本机设备名称").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.muted)
                TextField("我的 Mac", text: $name)
                    .letheField()
            }
            HStack(spacing: 8) {
                Button("保存并连接", action: save)
                    .buttonStyle(PrimaryPillButtonStyle())
                Button(testing ? "测试中…" : "测试连接", action: test)
                    .buttonStyle(SecondaryPillButtonStyle())
                    .disabled(testing)
            }
            .padding(.top, 2)
            if let connectionNotice { NoticeView(notice: connectionNotice) }
        }
        .lethePanel()
    }

    private var pairingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("手机快速配对").font(.system(size: 13.5, weight: .bold))
                Spacer()
                Button(model.pairingInProgress ? "生成中…" : "生成配对码") {
                    Task { await model.createPairing() }
                }
                .buttonStyle(SecondaryPillButtonStyle())
                .disabled(!model.hasSettings || model.pairingInProgress)
            }
            if let pairing = model.pairing {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = max(0, Int(ceil((protocolDate(pairing.expiresAt) ?? context.date).timeIntervalSince(context.date))))
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(pairing.code)
                                .font(.system(size: 26, weight: .bold, design: .monospaced))
                                .tracking(4)
                                .foregroundStyle(seconds > 0 ? Theme.accent : Theme.muted)
                                .textSelection(.enabled)
                            Spacer()
                            Button(copiedCode == pairing.code ? "✓ 已复制" : "复制") {
                                if model.copy(pairing.code) { copiedCode = pairing.code }
                            }
                            .buttonStyle(PrimaryPillButtonStyle())
                            .disabled(seconds == 0)
                        }
                        Text(seconds > 0 ? "在鸿蒙 App 输入同一服务器地址和配对码 · 剩余 \(seconds / 60) 分 \(seconds % 60) 秒"
                             : "配对码已过期，请重新生成。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.muted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .background(Theme.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
                }
            }
            if let notice = model.pairingNotice { NoticeView(notice: notice) }
        }
        .lethePanel()
    }

    private var devicesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("已注册设备").font(.system(size: 13.5, weight: .bold))
                Spacer()
                Text("\(model.devices.filter(\.online).count) 台在线")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Theme.accent)
            }
            if model.devices.isEmpty {
                Text("连接服务器后显示已注册的手机与电脑。")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.muted)
            } else {
                ForEach(model.devices) { device in
                    HStack(spacing: 8) {
                        Circle().fill(device.online ? Theme.pineLight : Theme.muted).frame(width: 6.5, height: 6.5)
                        Text(device.name).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                        Spacer()
                        Text("\(device.platform.label) · \(device.online ? "在线" : "离线")")
                            .font(.system(size: 11.5))
                            .foregroundStyle(device.online ? Theme.accent : Theme.muted)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(Theme.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
        }
        .lethePanel()
    }

    private var shortcutSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle("全局快捷键唤起", isOn: Binding(
                get: { model.settings.hotKeyEnabled },
                set: { model.setHotKey(enabled: $0, shortcut: model.settings.hotKey) }
            ))
            .font(.system(size: 13, weight: .medium))
            if model.settings.hotKeyEnabled {
                Picker("快捷键", selection: Binding(
                    get: { model.settings.hotKey },
                    set: { model.setHotKey(enabled: true, shortcut: $0) }
                )) {
                    ForEach(HotKeyShortcut.allCases) { key in Text(key.label).tag(key) }
                }
                .font(.system(size: 12.5))
            }
            if let notice = model.hotKeyNotice { NoticeView(notice: notice) }
            Divider()
            Toggle("登录 macOS 时自动启动", isOn: Binding(get: { model.loginEnabled }, set: { model.setLogin($0) }))
                .font(.system(size: 13, weight: .medium))
            if let notice = model.loginNotice { NoticeView(notice: notice) }
        }
        .lethePanel()
    }

    private func save() {
        do {
            try model.save(serverURL: serverURL, secret: secret, name: name)
            connectionNotice = Notice(text: "已保存并连接")
            onSaved()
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
