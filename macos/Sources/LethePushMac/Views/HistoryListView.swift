import SwiftUI

private enum MessageListTab: String, CaseIterable, Identifiable {
    case inbox, sent

    var id: Self { self }
}

struct HistoryListView: View {
    @ObservedObject var model: PushAppModel
    @State private var tab: MessageListTab = .inbox
    @State private var copiedID = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    tabButton(.inbox, title: "收件箱", badge: model.unreadInboxCount)
                    tabButton(.sent, title: "已发送", badge: 0)
                }
                .padding(3)
                .background(Theme.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))

                Spacer()

                Button {
                    Task { await model.refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Theme.muted)
                        .frame(width: 28, height: 28)
                        .background(Theme.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("刷新消息")
                .accessibilityLabel("刷新消息")
                .disabled(!model.hasSettings)
            }

            if let revealed = model.revealedBurn {
                revealedBurnCard(revealed)
            } else if tab == .inbox {
                inboxSection
            } else {
                sentSection
            }
        }
        .lethePanel(padding: 12)
        .onChange(of: model.unreadInboxCount) { oldCount, newCount in
            if newCount > oldCount { tab = .inbox }
        }
    }

    private func tabButton(_ target: MessageListTab, title: String, badge: Int) -> some View {
        let active = tab == target
        return Button {
            withAnimation(.easeOut(duration: 0.15)) { tab = target }
        } label: {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 12.5, weight: active ? .semibold : .medium))
                if badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Theme.pine, in: Capsule())
                }
            }
            .foregroundStyle(active ? Theme.ink : Theme.muted)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(active ? Theme.panel : Color.clear, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .shadow(color: active ? Theme.shadow : .clear, radius: 3, y: 1)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var inboxSection: some View {
        if model.inbox.isEmpty {
            emptyState(icon: "tray", title: "还没有收到消息", subtitle: "从手机或网页端发送后，这里会实时同步")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(model.inbox) { message in
                        inboxRow(message)
                    }
                }
                .padding(.vertical, 1)
            }
            .frame(height: 230)
        }
    }

    @ViewBuilder
    private var sentSection: some View {
        if model.history.isEmpty {
            emptyState(icon: "paperplane", title: "还没有发送记录", subtitle: "在上方输入内容或点「剪贴板」即可发送到手机")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(model.history) { message in
                        sentRow(message)
                    }
                }
                .padding(.vertical, 1)
            }
            .frame(height: 230)
        }
    }

    private func emptyState(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundStyle(Theme.accent)
                .frame(width: 40, height: 40)
                .background(Theme.softPine, in: Circle())
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            Text(subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 150)
    }

    private func revealedBurnCard(_ message: PushMessage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message.title ?? "阅后即焚").font(.system(size: 13.5, weight: .semibold))
            Text("内容已从服务器清除，关闭后无法再次打开。")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.amber)
            ScrollView {
                Text(message.content)
                    .font(.system(size: 13))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 130)
            .padding(9)
            .background(Theme.field, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            HStack(spacing: 8) {
                Button("复制内容") { copyWithFeedback(message.content, id: message.id) }
                    .buttonStyle(SecondaryPillButtonStyle())
                if let url = message.firstLink {
                    Button("打开链接") { model.openLink(url) }
                        .buttonStyle(SecondaryPillButtonStyle())
                }
                Spacer()
                Button("完成") { model.clearRevealedBurn() }
                    .buttonStyle(PrimaryPillButtonStyle())
            }
        }
    }

    private func inboxRow(_ message: PushMessage) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Circle()
                    .fill(message.burnAfterRead ? Theme.amber : Theme.pineLight)
                    .frame(width: 6, height: 6)
                Text(message.senderName ?? "其他设备")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .lineLimit(1)
                if let date = protocolDate(message.createdAt) {
                    Text(date.formatted(.dateTime.month().day().hour().minute()))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.muted)
                }
                Spacer()
                if message.burnAfterRead {
                    pill(message.locked ? "阅后即焚" : "已焚毁", fg: Theme.amber, bg: Theme.softAmber)
                } else if message.readAt == nil {
                    pill("未读", fg: .white, bg: Theme.pine)
                }
            }

            if let title = message.title {
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            }

            if message.burnAfterRead {
                Text(message.locked ? "点击下方「解锁」查看一次" : "内容已清除")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.amber)
            } else {
                Text(message.content)
                    .font(.system(size: 13))
                    .lineLimit(4)
                    .textSelection(.enabled)
            }

            HStack(spacing: 6) {
                if message.locked {
                    smallAction("解锁查看", fg: Theme.amber, bg: Theme.softAmber) {
                        Task { await model.unlock(message) }
                    }
                } else if message.allowsContentActions {
                    let isCopied = copiedID == message.id
                    smallAction(isCopied ? "✓ 已复制" : "复制", fg: .white, bg: Theme.pine) {
                        copyWithFeedback(message.content, id: message.id)
                        Task { await model.markRead(message) }
                    }
                    if let url = message.firstLink {
                        smallAction("打开链接", fg: Theme.accent, bg: Theme.softPine) {
                            model.openLink(url)
                            Task { await model.markRead(message) }
                        }
                    }
                    if message.readAt == nil {
                        smallAction("标为已读", fg: Theme.muted, bg: Theme.panel) {
                            Task { await model.markRead(message) }
                        }
                    }
                }
                Spacer()
                Button { Task { await model.delete(message) } } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.danger.opacity(0.85))
                        .padding(5)
                }
                .buttonStyle(.plain)
                .help("删除")
            }
        }
        .padding(10)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(message.readAt == nil && !message.burnAfterRead ? Theme.pineLight.opacity(0.45) : Theme.border, lineWidth: 1)
        )
    }

    private func sentRow(_ message: PushMessage) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                if let date = protocolDate(message.createdAt) {
                    Text(date.formatted(.dateTime.month().day().hour().minute()))
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.muted)
                }
                pill(message.status.label,
                     fg: message.status == .burned ? Theme.amber : Theme.accent,
                     bg: message.status == .burned ? Theme.softAmber : Theme.softPine)
                Spacer()
            }

            if let title = message.title {
                Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
            }

            if message.burnAfterRead {
                Text(message.burnedAt == nil ? "阅后即焚 · 等待接收方解锁" : "内容已清除")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.amber)
            } else {
                Text(message.content)
                    .font(.system(size: 13))
                    .lineLimit(3)
                    .textSelection(.enabled)
            }

            HStack(spacing: 6) {
                if message.allowsContentActions {
                    let isCopied = copiedID == message.id
                    smallAction(isCopied ? "✓ 已复制" : "复制", fg: Theme.accent, bg: Theme.softPine) {
                        copyWithFeedback(message.content, id: message.id)
                    }
                    smallAction("重发", fg: Theme.muted, bg: Theme.panel) {
                        Task { await model.resend(message) }
                    }
                }
                Spacer()
                Button { Task { await model.delete(message) } } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.danger.opacity(0.85))
                        .padding(5)
                }
                .buttonStyle(.plain)
                .help("删除")
            }
        }
        .padding(10)
        .background(Theme.field, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
    }

    private func pill(_ text: String, fg: Color, bg: Color) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(bg, in: Capsule())
    }

    private func smallAction(_ title: String, fg: Color, bg: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(fg)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(bg, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func copyWithFeedback(_ content: String, id: String) {
        if model.copy(content) {
            copiedID = id
            Task {
                try? await Task.sleep(for: .milliseconds(1400))
                if copiedID == id { copiedID = "" }
            }
        }
    }
}
