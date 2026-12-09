import Foundation
import Testing
@testable import LethePushMac

struct PushModelsTests {
    @Test func endpointEncodesWebSocketIdentity() throws {
        let endpoint = try PushEndpoint(serverURL: " https://example.com/push/ ", secret: "a+b&c",
                                        deviceID: "mac-one", name: "工作 Mac")
        let url = try endpoint.webSocketURL()
        #expect(url.scheme == "wss")
        #expect(url.path == "/push/ws")
        #expect(url.absoluteString.contains("token=a%2Bb%26c"))
        let query = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(query.first { $0.name == "name" }?.value == "工作 Mac")
        #expect(try endpoint.url("/api/health").absoluteString == "https://example.com/push/api/health")
    }

    @Test func invalidEndpointsAreRejected() {
        #expect(throws: PushClientError.self) {
            try PushEndpoint(serverURL: "file:///private/tmp", secret: "key", deviceID: "mac-one", name: "Mac")
        }
        #expect(throws: PushClientError.self) {
            try PushEndpoint(serverURL: "http://127.0.0.1:8787?token=key", secret: "key", deviceID: "mac-one", name: "Mac")
        }
        #expect(throws: PushClientError.self) {
            try PushEndpoint(serverURL: "http://127.0.0.1:8787", secret: " ", deviceID: "mac-one", name: "Mac")
        }
    }

    @Test func decodesLockedMessageAndMergesBurnReceipt() throws {
        let input = """
        {"type":"message:new","message":{
           "id":"test","seq":7,"title":"阅后即焚","content":"","contentType":"text",
           "senderDeviceId":"mac-one","targetDeviceId":null,"burnAfterRead":true,
           "expiresAt":"2025-01-01T12:10:00.000Z","createdAt":"2025-01-01T12:00:00.000Z",
           "deliveredAt":null,"readAt":null,"burnedAt":null,"locked":true}}
        """
        let event = try JSONDecoder().decode(SocketEvent.self, from: Data(input.utf8))
        guard case var .newMessage(message) = event else {
            Issue.record("Expected message:new")
            return
        }
        #expect(message.seq == 7)
        #expect(message.originalExpiry == 600)
        #expect(message.status == .sent)
        #expect(!message.allowsContentActions)
        let receipt = """
        {"type":"message:status","id":"test","deliveredAt":"2025-01-01T12:00:01.000Z",
         "readAt":"2025-01-01T12:00:02.000Z","burnedAt":"2025-01-01T12:00:02.000Z"}
        """
        let status = try JSONDecoder().decode(SocketEvent.self, from: Data(receipt.utf8))
        guard case let .status(update) = status else {
            Issue.record("Expected message:status")
            return
        }
        message.apply(update)
        message.apply(MessageReceipt(id: "test", deliveredAt: nil, readAt: nil, burnedAt: nil))
        #expect(message.status == .burned)
        #expect(!message.locked)
        #expect(message.content.isEmpty)
        #expect(message.deliveredAt == "2025-01-01T12:00:01.000Z")
    }

    @Test func expiryOptionsEncodeExpectedValues() throws {
        #expect(MessageExpiry.allCases.map(\.seconds) == [nil, 600, 3600, 86400, 604800])
        let encoded = try JSONEncoder().encode(NewPush(content: " a\n", title: nil, senderDeviceId: "mac-one",
                                                       senderName: "Mac", targetDeviceId: nil, burnAfterRead: false,
                                                       expiresInSeconds: MessageExpiry.oneHour.seconds))
        let value = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(value["content"] as? String == " a\n")
        #expect(value["expiresInSeconds"] as? Int == 3600)
        #expect(value["targetDeviceId"] == nil)
    }

    @Test func settingsRoundTripStoresIdentityAndShortcut() throws {
        let suite = "LethePushTests." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(defaults: defaults)
        let original = store.deviceID()
        let saved = PushSettings(serverURL: "http://192.168.0.42:8787", secret: "a-secret",
                                 name: "Test", hotKeyEnabled: false, hotKey: .commandOptionL)
        store.save(saved)
        #expect(store.load() == saved)
        #expect(SettingsStore(defaults: defaults).deviceID() == original)
    }

    @Test func decodesIncomingMessageWithSenderNameAndLink() throws {
        let input = """
        {"type":"message:new","message":{
           "id":"incoming-1","seq":9,"title":null,"content":"看这个 https://example.com/docs 很棒",
           "contentType":"text","senderDeviceId":"web-1","senderName":"Web 控制台","targetDeviceId":null,
           "burnAfterRead":false,"expiresAt":null,"createdAt":"2025-01-01T12:00:00.000Z",
           "deliveredAt":null,"readAt":null,"burnedAt":null,"locked":false}}
        """
        let event = try JSONDecoder().decode(SocketEvent.self, from: Data(input.utf8))
        guard case let .newMessage(message) = event else {
            Issue.record("Expected message:new")
            return
        }
        #expect(message.senderName == "Web 控制台")
        #expect(message.firstLink?.absoluteString == "https://example.com/docs")
    }
}
