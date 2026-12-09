import Foundation

enum DevicePlatform: String, Decodable, Sendable {
    case macos, harmonyos, web

    var label: String {
        switch self {
        case .macos: "Mac"
        case .harmonyos: "HarmonyOS"
        case .web: "Web"
        }
    }
}

struct PushDevice: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
    let platform: DevicePlatform
    let online: Bool
}

struct PushMessage: Decodable, Identifiable, Sendable {
    let id: String
    let seq: Int
    let title: String?
    var content: String
    let contentType: String
    let senderDeviceId: String?
    let senderName: String?
    let targetDeviceId: String?
    let burnAfterRead: Bool
    let createdAt: String
    let expiresAt: String?
    var deliveredAt: String?
    var readAt: String?
    var burnedAt: String?
    var locked: Bool

    var allowsContentActions: Bool { !locked && burnedAt == nil && !content.isEmpty }

    var firstLink: URL? {
        guard allowsContentActions,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else {
            return nil
        }
        let range = NSRange(content.startIndex..<content.endIndex, in: content)
        for match in detector.matches(in: content, options: [], range: range) {
            if let url = match.url, let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) {
                return url
            }
        }
        return nil
    }

    var status: MessageStatus {
        if burnedAt != nil { return .burned }
        if readAt != nil { return .read }
        if deliveredAt != nil { return .delivered }
        return .sent
    }

    var originalExpiry: Int? {
        guard let expiresAt, let end = protocolDate(expiresAt), let start = protocolDate(createdAt) else { return nil }
        return max(1, Int(end.timeIntervalSince(start).rounded()))
    }

    mutating func apply(_ receipt: MessageReceipt) {
        deliveredAt = deliveredAt ?? receipt.deliveredAt
        readAt = readAt ?? receipt.readAt
        burnedAt = burnedAt ?? receipt.burnedAt
        if burnedAt != nil {
            locked = false
            content = ""
        }
    }
}

enum MessageStatus {
    case sent, delivered, read, burned

    var label: String {
        switch self {
        case .sent: "已发送"
        case .delivered: "已送达"
        case .read: "已读"
        case .burned: "已焚毁"
        }
    }
}

struct MessageReceipt: Decodable, Sendable {
    let id: String
    let deliveredAt: String?
    let readAt: String?
    let burnedAt: String?
}

struct PairingCode: Decodable, Sendable {
    let code: String
    let expiresAt: String
}

struct HealthResponse: Decodable, Sendable {
    let ok: Bool
    let version: String
    let huaweiPushEnabled: Bool
    let onlineDevices: Int
    let lanUrls: [String]
}

struct MessageDraft: Equatable {
    var content = ""
    var title = ""
    var burnAfterRead = false
    var expiry: MessageExpiry = .never
    var targetDeviceId = ""
}

enum MessageExpiry: Int, CaseIterable, Identifiable {
    case never = 0, tenMinutes = 600, oneHour = 3600, oneDay = 86400, sevenDays = 604800

    var id: Self { self }
    var seconds: Int? { self == .never ? nil : rawValue }

    var label: String {
        switch self {
        case .never: "永不过期"
        case .tenMinutes: "10 分钟"
        case .oneHour: "1 小时"
        case .oneDay: "1 天"
        case .sevenDays: "7 天"
        }
    }
}

struct NewPush: Encodable, Sendable {
    let content: String
    let title: String?
    let senderDeviceId: String
    let senderName: String
    let targetDeviceId: String?
    let burnAfterRead: Bool
    let expiresInSeconds: Int?
}

struct PushDelivery: Decodable, Sendable {
    let websocketDeliveredCount: Int
    let huaweiPushAttempted: Int
    let huaweiPushSucceeded: Int
    let huaweiPushErrors: [String]
}

struct SendResult: Decodable, Sendable {
    let message: PushMessage
    let delivery: PushDelivery
}

enum SocketEvent: Decodable, Sendable {
    case connected([PushDevice])
    case devicesUpdated([PushDevice])
    case newMessage(PushMessage)
    case status(MessageReceipt)
    case deleted(String)
    case pong
    case unrecognized

    private enum Keys: String, CodingKey {
        case type, devices, message, id
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: Keys.self)
        switch try fields.decode(String.self, forKey: .type) {
        case "connected": self = .connected(try fields.decode([PushDevice].self, forKey: .devices))
        case "devices:updated": self = .devicesUpdated(try fields.decode([PushDevice].self, forKey: .devices))
        case "message:new": self = .newMessage(try fields.decode(PushMessage.self, forKey: .message))
        case "message:status": self = .status(try MessageReceipt(from: decoder))
        case "message:deleted": self = .deleted(try fields.decode(String.self, forKey: .id))
        case "pong": self = .pong
        default: self = .unrecognized
        }
    }
}

enum ConnectionState: Equatable {
    case unconfigured, connecting, online, reconnecting

    var label: String {
        switch self {
        case .unconfigured: "未配置"
        case .connecting: "连接中"
        case .online: "实时在线"
        case .reconnecting: "正在重连"
        }
    }
}

func protocolDate(_ value: String) -> Date? {
    let precise = ISO8601DateFormatter()
    precise.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return precise.date(from: value) ?? ISO8601DateFormatter().date(from: value)
}
