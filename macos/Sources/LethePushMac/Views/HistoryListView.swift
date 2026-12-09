import SwiftUI

private enum MessageListTab: String, CaseIterable, Identifiable {
    case inbox, sent

    var id: Self { self }
}

struct HistoryListView: View {
    @ObservedObject var model: PushAppModel
    @State private var tab: MessageListTab = .inbox

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker("", selection: $tab) {
                    Text(model.unreadInboxCount > 0 ? "收件箱 (\(model.unreadInboxCount))" : "收件箱")
                        .tag(MessageListTab.inbox)
                    Text("已发送").tag(MessageListTab.sent)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Button {
                    Task { await model.refreshAll() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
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
        .lethePanel()
        .onChange(of: model.unreadInboxCount) { oldCount, newCount in
            if newCount > oldCount { tab = .inbox }
        }
    }

    @ViewBuilder
    private var inboxSection: some View {
        if model.inbox.isEmpty {
            Text("还没有收到来自手机或网页的消息")
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 9) {
                    ForEach(model.inbox) { message in
                        inboxRow(message)
                        if message.id != model.inbox.last?.id { Divider() }
                    }
                }
            }
            .frame(maxHeight: 210)
        }
    }

    @ViewBuilder
    private var sentSection: some View {
        if model.history.isEmpty {
            Text("还没有发送记录")
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 9) {
                    ForEach(model.history) { message in
                        sentRow(message)
                        if message.id != model.history.last?.id { Divider() }
                    }
                }
            }
            .frame(maxHeight: 210)
        }
    }

    private func revealedBurnCard(_ message: PushMessage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(message.title ?? "阅后即焚").font(.subheadline.weight(.semibold))
            Text("内容已从服务器清除，关闭后无法再次打开。")
                .font(.caption)
                .foregroundStyle(Theme.amber)
            ScrollView {
                Text(message.content)
                    .font(.subheadline)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(maxHeight: 130)
            .padding(8)
            .background(Theme.canvas, in: RoundedRectangle(cornerRadius: 8))
            HStack(spacing: 8) {
                Button("复制内容") { model.copy(message.content) }
                    .buttonStyle(.bordered)
                if let url = message.firstLink {
                    Button("打开链接") { model.openLink(url) }
                        .buttonStyle(.bordered)
                }
                Spacer()
                Button("完成") { model.clearRevealedBurn() }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.pine)
            }
            .font(.caption)
        }
    }

    private func inboxRow(_ message: PushMessage) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(message.senderName ?? "其他设备")
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Theme.softPine, in: Capsule())
                    .lineLimit(1)
                if let date = protocolDate(message.createdAt) {
                    Text(date.formatted(.dateTime.month().day().hour().minute()))
                        .foregroundStyle(Theme.muted)
                }
                if message.burnAfterRead {
                    Text(message.locked ? "阅后即焚" : "已焚毁")
                        .foregroundStyle(Theme.amber)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.softAmber, in: Capsule())
                } else if message.readAt == nil {
                    Text("未读")
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.pine, in: Capsule())
                }
                Spacer()
                if message.locked {
                    Button("解锁") { Task { await model.unlock(message) } }
                        .foregroundStyle(Theme.amber)
                } else if message.allowsContentActions {
                    Button {
                        model.copy(message.content)
                        Task { await model.markRead(message) }
                    } label: { Image(systemName: "doc.on.doc") }
                        .help("复制").accessibilityLabel("复制")
                    if let url = message.firstLink {
                        Button {
                            model.openLink(url)
                            Task { await model.markRead(message) }
                        } label: { Image(systemName: "safari") }
                            .help("打开链接").accessibilityLabel("打开链接")
                    }
                    if message.readAt == nil {
                        Button { Task { await model.markRead(message) } } label: { Image(systemName: "checkmark") }
                            .help("标为已读").accessibilityLabel("标为已读")
                    }
                }
                Button { Task { await model.delete(message) } } label: { Image(systemName: "trash") }
                    .help("删除").accessibilityLabel("删除")
                    .foregroundStyle(Theme.danger)
            }
            .font(.caption)
            .buttonStyle(.borderless)
            if let title = message.title { Text(title).font(.subheadline.weight(.semibold)).lineLimit(1) }
            if message.burnAfterRead {
                Text(message.locked ? "点击右上角「解锁」查看一次" : "内容已清除")
                    .font(.subheadline)
                    .foregroundStyle(Theme.amber)
            } else {
                Text(message.content).font(.subheadline).lineLimit(4).textSelection(.enabled)
            }
        }
    }

    private func sentRow(_ message: PushMessage) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if let date = protocolDate(message.createdAt) {
                    Text(date.formatted(.dateTime.month().day().hour().minute()))
                        .foregroundStyle(Theme.muted)
                }
                Text(message.status.label)
                    .foregroundStyle(message.status == .burned ? Theme.amber : Theme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(message.status == .burned ? Theme.softAmber : Theme.softPine, in: Capsule())
                Spacer()
                Button { model.copy(message.content) } label: { Image(systemName: "doc.on.doc") }
                    .help("复制").accessibilityLabel("复制")
                    .disabled(!message.allowsContentActions)
                Button { Task { await model.resend(message) } } label: { Image(systemName: "arrow.clockwise") }
                    .help("重新发送").accessibilityLabel("重新发送")
                    .disabled(!message.allowsContentActions || model.sending)
                Button { Task { await model.delete(message) } } label: { Image(systemName: "trash") }
                    .help("删除").accessibilityLabel("删除")
                    .foregroundStyle(Theme.danger)
            }
            .font(.caption)
            .buttonStyle(.borderless)
            if let title = message.title { Text(title).font(.subheadline.weight(.semibold)).lineLimit(1) }
            if message.burnAfterRead {
                Text(message.burnedAt == nil ? "阅后即焚 · 等待接收方解锁" : "内容已清除")
                    .font(.subheadline)
                    .foregroundStyle(Theme.amber)
            } else {
                Text(message.content).font(.subheadline).lineLimit(3).textSelection(.enabled)
            }
        }
    }
}
