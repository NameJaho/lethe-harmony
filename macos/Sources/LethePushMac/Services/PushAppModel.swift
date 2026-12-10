import AppKit
import ServiceManagement
import SwiftUI
import UserNotifications

struct Notice {
    let text: String
    var isError = false
}

@MainActor
final class PushAppModel: ObservableObject {
    @Published private(set) var settings: PushSettings
    @Published private(set) var connection: ConnectionState = .unconfigured
    @Published private(set) var devices: [PushDevice] = []
    @Published private(set) var history: [PushMessage] = []
    @Published private(set) var inbox: [PushMessage] = []
    @Published private(set) var revealedBurn: PushMessage?
    @Published private(set) var pairing: PairingCode?
    @Published private(set) var pairingInProgress = false
    @Published private(set) var pairingNotice: Notice?
    @Published private(set) var hotKeyNotice: Notice?
    @Published private(set) var loginEnabled = false
    @Published private(set) var loginNotice: Notice?
    @Published private(set) var sending = false
    @Published private(set) var notice: Notice?
    @Published var draft = MessageDraft()

    let deviceID: String
    var hasSettings: Bool { endpoint != nil }
    var phones: [PushDevice] { devices.filter { $0.platform == .harmonyos } }
    var receivers: [PushDevice] { devices.filter { $0.id != deviceID } }
    var onlinePhoneCount: Int { connection == .online ? phones.filter(\.online).count : 0 }
    var onlineOtherCount: Int { connection == .online ? receivers.filter(\.online).count : 0 }
    var unreadInboxCount: Int { inbox.filter { $0.burnedAt == nil && $0.readAt == nil }.count }

    private let store: SettingsStore
    private let socket = WebSocketClient()
    private lazy var hotKey = HotKeyManager { [weak self] in self?.toggleMenuBar() }
    private var pollTask: Task<Void, Never>?
    private var endpoint: PushEndpoint?
    private var generation = 0
    private var historyRequest = 0
    private var inboxRequest = 0
    // Receipts can arrive before the corresponding POST or history response.
    private var receipts: [String: MessageReceipt] = [:]
    private var deleted = Set<String>()
    private var notifiedIDs = Set<String>()

    init(store: SettingsStore = SettingsStore()) {
        self.store = store
        settings = store.load()
        deviceID = store.deviceID()
    }

    func start() {
        applyHotKey()
        refreshLoginStatus()
        requestNotificationPermissionIfBundled()
        connect()
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        socket.stop()
        hotKey.stop()
    }

    func save(serverURL: String, secret: String, name: String) throws {
        let value = try PushEndpoint(serverURL: serverURL, secret: secret, deviceID: deviceID, name: name)
        settings.serverURL = value.origin.absoluteString
        settings.secret = value.secret
        settings.name = value.name
        store.save(settings)
        if value != endpoint || connection != .online { connect() }
    }

    func test(serverURL: String, secret: String, name: String) async throws -> HealthResponse {
        let value = try PushEndpoint(serverURL: serverURL, secret: secret, deviceID: deviceID, name: name)
        let client = PushAPIClient(endpoint: value)
        let health = try await client.health()
        _ = try await client.devices()
        guard health.ok else { throw PushClientError.invalidResponse }
        return health
    }

    func setHotKey(enabled: Bool, shortcut: HotKeyShortcut) {
        settings.hotKeyEnabled = enabled
        settings.hotKey = shortcut
        store.save(settings)
        applyHotKey()
    }

    func setLogin(_ enabled: Bool) {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            loginNotice = Notice(text: "请从 LethePush.app 启动后设置开机启动。", isError: true)
            return
        }
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            refreshLoginStatus()
        } catch {
            refreshLoginStatus()
            loginNotice = Notice(text: "无法更改开机启动。\(error.localizedDescription)", isError: true)
        }
    }

    func refreshLoginStatus() {
        guard Bundle.main.bundleURL.pathExtension == "app" else {
            loginEnabled = false
            return
        }
        let status = SMAppService.mainApp.status
        loginEnabled = status == .enabled || status == .requiresApproval
        loginNotice = status == .requiresApproval ? Notice(text: "请在系统设置的登录项中批准 Lethe Push。") : nil
    }

    func createPairing() async {
        guard let endpoint, !pairingInProgress else { return }
        let current = generation
        pairingInProgress = true
        pairingNotice = nil
        defer { if current == generation { pairingInProgress = false } }
        do {
            let result = try await PushAPIClient(endpoint: endpoint).pair()
            if current == generation { pairing = result }
        } catch {
            if current == generation { pairingNotice = Notice(text: error.localizedDescription, isError: true) }
        }
    }

    @discardableResult
    func copy(_ value: String) -> Bool {
        NSPasteboard.general.clearContents()
        let success = NSPasteboard.general.setString(value, forType: .string)
        if success {
            notice = Notice(text: "已复制")
        } else {
            notice = Notice(text: "复制失败", isError: true)
        }
        return success
    }

    func openLink(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    func sendDraft() async {
        let snapshot = draft
        if await send(snapshot.content, title: snapshot.title, target: snapshot.targetDeviceId,
                      burn: snapshot.burnAfterRead, expiry: snapshot.expiry.seconds), draft == snapshot {
            draft.content = ""
        }
    }

    func sendClipboard() async {
        guard let content = NSPasteboard.general.string(forType: .string),
              !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            notice = Notice(text: "剪贴板没有可发送的文本。", isError: true)
            return
        }
        let options = draft
        _ = await send(content, title: options.title, target: options.targetDeviceId,
                       burn: options.burnAfterRead, expiry: options.expiry.seconds)
    }

    func resend(_ message: PushMessage) async {
        guard message.allowsContentActions else { return }
        _ = await send(message.content, title: message.title, target: message.targetDeviceId,
                       burn: message.burnAfterRead, expiry: message.originalExpiry)
    }

    func markRead(_ message: PushMessage) async {
        guard let endpoint, !message.burnAfterRead, message.readAt == nil else { return }
        let current = generation
        do {
            let updated = try await PushAPIClient(endpoint: endpoint).read(message.id)
            guard current == generation else { return }
            upsertInbox(updated)
        } catch {
            if current == generation { notice = Notice(text: error.localizedDescription, isError: true) }
        }
    }

    func unlock(_ message: PushMessage) async {
        guard let endpoint, message.locked else { return }
        let current = generation
        do {
            let revealed = try await PushAPIClient(endpoint: endpoint).read(message.id)
            guard current == generation else { return }
            revealedBurn = revealed
            var burned = revealed
            burned.content = ""
            burned.locked = false
            upsertInbox(burned)
        } catch {
            if current == generation { notice = Notice(text: error.localizedDescription, isError: true) }
        }
    }

    func clearRevealedBurn() {
        revealedBurn = nil
    }

    func refreshAll() async {
        await refreshInbox()
        await refreshHistory()
    }

    func delete(_ message: PushMessage) async {
        guard let endpoint else { return }
        let current = generation
        do {
            try await PushAPIClient(endpoint: endpoint).delete(message.id)
            guard current == generation else { return }
            remove(message.id)
            notice = Notice(text: "已删除")
        } catch PushClientError.server(404, _) {
            if current == generation { remove(message.id) }
        } catch {
            if current == generation { notice = Notice(text: error.localizedDescription, isError: true) }
        }
    }

    private func send(_ content: String, title: String?, target: String?, burn: Bool, expiry: Int?) async -> Bool {
        guard let endpoint, !sending, !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let cleanTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let current = generation
        sending = true
        notice = nil
        defer { if current == generation { sending = false } }
        do {
            let result = try await PushAPIClient(endpoint: endpoint).send(NewPush(
                content: content, title: cleanTitle == "" ? nil : cleanTitle, senderDeviceId: deviceID,
                senderName: endpoint.name, targetDeviceId: target == "" ? nil : target,
                burnAfterRead: burn, expiresInSeconds: expiry
            ))
            guard current == generation else { return false }
            upsertHistory(result.message)
            historyRequest += 1
            Task { await refreshHistory() }
            let delivery = result.delivery
            if !delivery.huaweiPushErrors.isEmpty {
                notice = Notice(text: "消息已保存 · \(delivery.huaweiPushErrors.count) 台离线设备的华为推送失败。",
                                isError: true)
            } else if delivery.websocketDeliveredCount > 0 {
                notice = Notice(text: "已发送 · \(delivery.websocketDeliveredCount) 台设备实时接收")
            } else if delivery.huaweiPushSucceeded > 0 {
                notice = Notice(text: "已发送 · 华为推送已受理")
            } else {
                notice = Notice(text: "已保存 · 设备上线后同步")
            }
            return true
        } catch {
            if current == generation { notice = Notice(text: error.localizedDescription, isError: true) }
            return false
        }
    }

    private func connect() {
        pollTask?.cancel()
        pollTask = nil
        socket.stop()
        generation += 1
        let current = generation
        receipts.removeAll()
        deleted.removeAll()
        notifiedIDs.removeAll()
        devices = []
        history = []
        inbox = []
        revealedBurn = nil
        pairing = nil
        pairingInProgress = false
        pairingNotice = nil
        notice = nil
        sending = false
        draft.targetDeviceId = ""
        endpoint = try? PushEndpoint(serverURL: settings.serverURL, secret: settings.secret, deviceID: deviceID, name: settings.name)
        guard let endpoint else {
            connection = .unconfigured
            return
        }
        let client = PushAPIClient(endpoint: endpoint)
        socket.start(endpoint: endpoint, onState: { [weak self] state in self?.connection = state },
                     onEvent: { [weak self] event in self?.handle(event) })
        Task {
            try? await client.register()
            guard current == generation else { return }
            await refreshAll()
        }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled, let self, self.generation == current else { break }
                if self.connection != .online {
                    await self.refreshAll()
                }
            }
        }
    }

    private func refreshHistory() async {
        guard let endpoint else { return }
        historyRequest += 1
        let request = historyRequest
        let current = generation
        guard let rows = try? await PushAPIClient(endpoint: endpoint).history(),
              current == generation, request == historyRequest else { return }
        history = rows.filter { !deleted.contains($0.id) }.map(applyingReceipt)
    }

    private func refreshInbox() async {
        guard let endpoint else { return }
        inboxRequest += 1
        let request = inboxRequest
        let current = generation
        guard let rows = try? await PushAPIClient(endpoint: endpoint).inbox(),
              current == generation, request == inboxRequest else { return }
        let filtered = rows.filter { !deleted.contains($0.id) }.map(applyingReceipt)
        inbox = filtered
        for message in filtered {
            notifiedIDs.insert(message.id)
            if message.deliveredAt == nil {
                Task { await acknowledge(message.id, current: current) }
            }
        }
    }

    private func acknowledge(_ id: String, current: Int) async {
        guard current == generation else { return }
        if await socket.sendAck(id) { return }
        guard let endpoint, current == generation else { return }
        if let receipt = try? await PushAPIClient(endpoint: endpoint).acknowledge(id), current == generation {
            applyReceipt(receipt)
        }
    }

    private func handle(_ event: SocketEvent) {
        switch event {
        case let .connected(devices):
            updateDevices(devices)
            Task { await refreshAll() }
        case let .devicesUpdated(devices):
            updateDevices(devices)
        case let .status(receipt):
            applyReceipt(receipt)
        case let .deleted(id):
            remove(id)
        case let .newMessage(message):
            if message.senderDeviceId == deviceID {
                upsertHistory(message)
            } else {
                upsertInbox(message)
                let current = generation
                if message.deliveredAt == nil {
                    Task { await acknowledge(message.id, current: current) }
                }
                postNotificationIfNeeded(for: message)
            }
        case .pong, .unrecognized:
            break
        }
    }

    private func applyReceipt(_ receipt: MessageReceipt) {
        if receipts.count >= 256 && receipts[receipt.id] == nil { receipts.removeAll(keepingCapacity: true) }
        receipts[receipt.id] = receipt
        if let index = history.firstIndex(where: { $0.id == receipt.id }) {
            history[index].apply(receipt)
        }
        if let index = inbox.firstIndex(where: { $0.id == receipt.id }) {
            inbox[index].apply(receipt)
        }
    }

    private func updateDevices(_ devices: [PushDevice]) {
        self.devices = devices
        if !draft.targetDeviceId.isEmpty && !receivers.contains(where: { $0.id == draft.targetDeviceId }) {
            draft.targetDeviceId = ""
        }
    }

    private func applyingReceipt(_ message: PushMessage) -> PushMessage {
        var result = message
        if let receipt = receipts[message.id] { result.apply(receipt) }
        return result
    }

    private func upsertHistory(_ message: PushMessage) {
        guard !deleted.contains(message.id) else { return }
        history.removeAll { $0.id == message.id }
        history.append(applyingReceipt(message))
        history.sort { $0.seq > $1.seq }
        if history.count > 40 { history.removeLast(history.count - 40) }
    }

    private func upsertInbox(_ message: PushMessage) {
        guard !deleted.contains(message.id) else { return }
        inbox.removeAll { $0.id == message.id }
        inbox.append(applyingReceipt(message))
        inbox.sort { $0.seq > $1.seq }
        if inbox.count > 40 { inbox.removeLast(inbox.count - 40) }
    }

    private func remove(_ id: String) {
        if deleted.count >= 256 { deleted.removeAll(keepingCapacity: true) }
        deleted.insert(id)
        receipts.removeValue(forKey: id)
        history.removeAll { $0.id == id }
        inbox.removeAll { $0.id == id }
        if revealedBurn?.id == id { revealedBurn = nil }
    }

    private func requestNotificationPermissionIfBundled() {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        }
    }

    private func postNotificationIfNeeded(for message: PushMessage) {
        guard Bundle.main.bundleURL.pathExtension == "app", !notifiedIDs.contains(message.id) else { return }
        notifiedIDs.insert(message.id)
        let content = UNMutableNotificationContent()
        content.title = message.title ?? "收到来自 \(message.senderName ?? "其他设备") 的消息"
        content.body = message.burnAfterRead ? "收到一条阅后即焚消息，点击菜单栏解锁查看" : message.content
        content.sound = .default
        let request = UNNotificationRequest(identifier: "lethe-\(message.id)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }

    private func applyHotKey() {
        let status = hotKey.configure(settings.hotKeyEnabled ? settings.hotKey : nil)
        hotKeyNotice = status == 0 ? nil : Notice(text: "无法注册 \(settings.hotKey.label)，可选择另一个快捷键。", isError: true)
    }

    private func toggleMenuBar() {
        NSApp.activate(ignoringOtherApps: true)
        for window in NSApp.windows where NSStringFromClass(type(of: window)).hasSuffix("NSStatusBarWindow") {
            if let button = statusButton(in: window.contentView) {
                button.performClick(button)
                return
            }
        }
    }

    private func statusButton(in view: NSView?) -> NSStatusBarButton? {
        guard let view else { return nil }
        if let button = view as? NSStatusBarButton, button.action != nil { return button }
        for child in view.subviews {
            if let button = statusButton(in: child) { return button }
        }
        return nil
    }
}
