import SwiftUI

struct ComposerView: View {
    @ObservedObject var model: PushAppModel
    let focusRequest: UUID
    @State private var expanded = false
    @FocusState private var focused: Bool

    private var canSend: Bool {
        model.hasSettings && !model.sending && !model.draft.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("发送消息").font(.headline)
            ZStack(alignment: .topLeading) {
                TextEditor(text: $model.draft.content)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(5)
                    .focused($focused)
                    .accessibilityLabel("消息内容")
                    .onKeyPress(.return, phases: .down) { press in
                        guard press.modifiers.contains(.command) else { return .ignored }
                        if canSend { submit() }
                        return .handled
                    }
                if model.draft.content.isEmpty {
                    Text("输入文本、链接或代码片段…")
                        .foregroundStyle(Theme.muted)
                        .padding(.top, 8)
                        .padding(.leading, 11)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(height: 95)
            .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(focused ? Theme.accent : Theme.border))

            DisclosureGroup("发送选项", isExpanded: $expanded) {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("标题（可选）", text: $model.draft.title)
                    HStack {
                        Picker("过期", selection: $model.draft.expiry) {
                            ForEach(MessageExpiry.allCases) { option in Text(option.label).tag(option) }
                        }
                        Picker("目标", selection: $model.draft.targetDeviceId) {
                            Text("所有设备").tag("")
                            ForEach(model.receivers) { device in
                                Text("\(device.name)（\(device.platform.label)\(device.online ? "" : " · 离线")）").tag(device.id)
                            }
                        }
                    }
                    Toggle("阅后即焚", isOn: $model.draft.burnAfterRead)
                        .foregroundStyle(Theme.amber)
                }
                .padding(.top, 8)
            }
            .font(.subheadline)

            HStack(spacing: 8) {
                Button(action: submit) {
                    Label(model.sending ? "发送中" : "一键发送", systemImage: "arrow.up.right")
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.pine)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canSend)
                .help("⌘↩ 发送")

                Button {
                    Task { await model.sendClipboard() }
                } label: {
                    Label("发送剪贴板", systemImage: "clipboard")
                }
                .buttonStyle(.bordered)
                .disabled(!model.hasSettings || model.sending)
            }
            if let notice = model.notice { NoticeView(notice: notice) }
        }
        .lethePanel()
        .task(id: focusRequest) {
            await Task.yield()
            focused = true
        }
    }

    private func submit() {
        Task { await model.sendDraft() }
    }
}
