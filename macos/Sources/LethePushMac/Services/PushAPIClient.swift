import Foundation

enum PushClientError: LocalizedError {
    case badURL, missingSecret, invalidName, invalidResponse, server(Int, String)

    var errorDescription: String? {
        switch self {
        case .badURL: "请输入有效的 HTTP 或 HTTPS 服务器地址。"
        case .missingSecret: "请输入服务器的 Channel Secret。"
        case .invalidName: "设备名称需要包含 1–128 个字符。"
        case .invalidResponse: "服务器返回了无法识别的响应。"
        case let .server(code, message): message.isEmpty ? "服务器返回 HTTP \(code)。" : message
        }
    }
}

struct PushEndpoint: Equatable, Sendable {
    let origin: URL
    let secret: String
    let deviceID: String
    let name: String

    init(serverURL: String, secret: String, deviceID: String, name: String) throws {
        let address = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: address),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil
        else { throw PushClientError.badURL }
        parts.scheme = scheme
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        guard let url = parts.url else { throw PushClientError.badURL }
        let cleanedSecret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedSecret.isEmpty, !cleanedSecret.contains(where: \.isWhitespace) else {
            throw PushClientError.missingSecret
        }
        let cleanedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedName.isEmpty, cleanedName.utf16.count <= 128 else { throw PushClientError.invalidName }
        origin = url
        self.secret = cleanedSecret
        self.deviceID = deviceID
        self.name = cleanedName
    }

    func url(_ path: String, query: [URLQueryItem] = []) throws -> URL {
        guard var parts = URLComponents(url: origin, resolvingAgainstBaseURL: false) else { throw PushClientError.badURL }
        parts.path += path
        if !query.isEmpty { parts.queryItems = query }
        // Form-style URL parsers treat an unescaped "+" as a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { throw PushClientError.badURL }
        return url
    }

    func webSocketURL() throws -> URL {
        let url = try url("/ws", query: [
            URLQueryItem(name: "token", value: secret),
            URLQueryItem(name: "deviceId", value: deviceID),
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "platform", value: "macos")
        ])
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { throw PushClientError.badURL }
        parts.scheme = origin.scheme == "https" ? "wss" : "ws"
        guard let socketURL = parts.url else { throw PushClientError.badURL }
        return socketURL
    }
}

final class PushAPIClient: Sendable {
    private struct DeviceRegistration: Encodable {
        let deviceId: String
        let name: String
        let platform = "macos"
    }

    private struct Devices: Decodable { let devices: [PushDevice] }
    private struct History: Decodable { let messages: [PushMessage] }
    private struct MessageEnvelope: Decodable { let message: PushMessage }
    private struct APIError: Decodable { let error: String }

    let endpoint: PushEndpoint
    private let session: URLSession

    init(endpoint: PushEndpoint, session: URLSession = .shared) {
        self.endpoint = endpoint
        self.session = session
    }

    func health() async throws -> HealthResponse {
        let data = try await request("/api/health", authenticated: false)
        return try JSONDecoder().decode(HealthResponse.self, from: data)
    }

    func register() async throws {
        let payload = DeviceRegistration(deviceId: endpoint.deviceID, name: endpoint.name)
        _ = try await request("/api/devices/register", method: "POST", body: JSONEncoder().encode(payload))
    }

    func devices() async throws -> [PushDevice] {
        let data = try await request("/api/devices")
        return try JSONDecoder().decode(Devices.self, from: data).devices
    }

    func history() async throws -> [PushMessage] {
        let data = try await request("/api/messages", query: [
            URLQueryItem(name: "senderDeviceId", value: endpoint.deviceID),
            URLQueryItem(name: "includeBurned", value: "true"),
            URLQueryItem(name: "order", value: "desc"),
            URLQueryItem(name: "limit", value: "40")
        ])
        return try JSONDecoder().decode(History.self, from: data).messages
    }

    func inbox() async throws -> [PushMessage] {
        let data = try await request("/api/messages", query: [
            URLQueryItem(name: "deviceId", value: endpoint.deviceID),
            URLQueryItem(name: "includeBurned", value: "true"),
            URLQueryItem(name: "order", value: "desc"),
            URLQueryItem(name: "limit", value: "40")
        ])
        return try JSONDecoder().decode(History.self, from: data).messages
    }

    func acknowledge(_ id: String) async throws -> MessageReceipt {
        let data = try await request("/api/messages/\(id)/ack", method: "POST")
        return try JSONDecoder().decode(MessageReceipt.self, from: data)
    }

    func read(_ id: String) async throws -> PushMessage {
        let data = try await request("/api/messages/\(id)/read", method: "POST")
        return try JSONDecoder().decode(MessageEnvelope.self, from: data).message
    }

    func pair() async throws -> PairingCode {
        let data = try await request("/api/pairing", method: "POST")
        return try JSONDecoder().decode(PairingCode.self, from: data)
    }

    func send(_ message: NewPush) async throws -> SendResult {
        let data = try await request("/api/messages", method: "POST", body: JSONEncoder().encode(message))
        return try JSONDecoder().decode(SendResult.self, from: data)
    }

    func delete(_ id: String) async throws {
        _ = try await request("/api/messages/\(id)", method: "DELETE")
    }

    private func request(
        _ path: String, method: String = "GET", query: [URLQueryItem] = [],
        body: Data? = nil, authenticated: Bool = true
    ) async throws -> Data {
        var request = URLRequest(url: try endpoint.url(path, query: query), cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        request.timeoutInterval = 12
        if authenticated { request.setValue("Bearer \(endpoint.secret)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw PushClientError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let reason = (try? JSONDecoder().decode(APIError.self, from: data))?.error ?? ""
            throw PushClientError.server(http.statusCode, reason)
        }
        return data
    }
}
