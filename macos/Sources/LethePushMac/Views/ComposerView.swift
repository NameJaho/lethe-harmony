import SwiftUI

struct ComposerView: View {
    @ObservedObject var model: PushAppModel
    let focusRequest: UUID
    @State private var expanded = false
    @State private var sentFlash = false
    @FocusState private var focused: Bool

    private var canSend: Bool {
        model.hasSettings && !model.sending && !model.draft.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topLeading) {
                TextEditor(text: $model.draft.content)
                    .font(.system(size: 13.5))
                    .lineSpacing(3)
                    .scrollContentBackground(.hidden)
                    .padding(7)
                    .focused($focused)
                    .accessibilityLabel("消息内容")
                    .onKeyPress(.return, phases: .down) { press in
                        guard press.modifiers.contains(.command) else { return .ignored }
                        if canSend { submit() }
                        return .handled
                    }
                if model.draft.content.isEmpty {
                    Text("输入内容或粘贴链接，⌘↩ 一键发送到手机…")
                        .font(.system(size: 13.5))
                        .foregroundStyle(Theme.muted)
                        .padding(.top, 11)
                        .padding(.leading, 12)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .frame(height: 92)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(focused ? Theme.pineLight : Theme.border, lineWidth: focused ? 1.5 : 1)
            )
            .animation(.easeOut(duration: 0.15), value: focused)

            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("标题（可选）", text: $model.draft.title)
                        .letheField()
                    HStack(spacing: 8) {
                        Picker("目标", selection: $model.draft.targetDeviceId) {
                            Text("所有设备").tag("")
                            ForEach(model.receivers) { device in
                                Text("\(device.name)（\(device.platform.label)\(device.online ? "" : " · 离线")）").tag(device.id)
                            }
                        }
                        .labelsHidden()
                        Picker("过期", selection: $model.draft.expiry) {
                            ForEach(MessageExpiry.allCases) { option in Text(option.label).tag(option) }
                        }
                        .labelsHidden()
                        .frame(width: 96)
                    }
                    Toggle(isOn: $model.draft.burnAfterRead) {
                        Label("阅后即焚（手机查看一次后销毁）", systemImage: "flame.fill")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(model.draft.burnAfterRead ? Theme.amber : Theme.muted)
                    }
                    .toggleStyle(.checkbox)
                }
                .padding(10)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            HStack(spacing: 8) {
                Button {
                    withAnimation(.easeOut(duration: 0.18)) { expanded.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: expanded ? "chevron.up" : "slider.horizontal.3")
                        Text("选项")
                    }
                }
                .buttonStyle(SecondaryPillButtonStyle())
                .help("标题 / 目标设备 / 阅后即焚")

                Button {
                    Task { await model.sendClipboard() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.clipboard")
                        Text("剪贴板")
                    }
                }
                .buttonStyle(SecondaryPillButtonStyle())
                .disabled(!model.hasSettings || model.sending)
                .help("直接发送当前剪贴板内容")

                if !model.draft.content.isEmpty {
                    Button {
                        model.draft.content = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Theme.muted)
                    }
                    .buttonStyle(.plain)
                    .help("清空输入")
                }

                Spacer(minLength: 4)

                Button(action: submit) {
                    HStack(spacing: 5) {
                        Image(systemName: sentFlash ? "checkmark" : "paperplane.fill")
                        Text(model.sending ? "发送中…" : (sentFlash ? "已发送" : "发送"))
                    }
                }
                .buttonStyle(PrimaryPillButtonStyle())
                .disabled(!canSend)
                .help("⌘↩ 一键发送")
            }

            if let notice = model.notice { NoticeView(notice: notice) }
        }
        .lethePanel(padding: 12)
        .task(id: focusRequest) {
            try? await Task.sleep(for: .milliseconds(60))
            focused = true
        }
    }

    private func submit() {
        Task {
            await model.sendDraft()
            if model.notice?.isError != true {
                sentFlash = true
                try? await Task.sleep(for: .milliseconds(1100))
                sentFlash = false
            }
        }
    }
}
