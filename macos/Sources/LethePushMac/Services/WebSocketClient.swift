import Foundation

@MainActor
final class WebSocketClient {
    private var receiveTask: Task<Void, Never>?
    private var socket: URLSessionWebSocketTask?
    private var generation = 0
    private var lastReply = ContinuousClock.now

    func start(
        endpoint: PushEndpoint,
        onState: @escaping (ConnectionState) -> Void,
        onEvent: @escaping (SocketEvent) -> Void
    ) {
        stop()
        let current = generation
        onState(.connecting)
        receiveTask = Task { [weak self] in
            await self?.receive(endpoint: endpoint, generation: current, onState: onState, onEvent: onEvent)
        }
    }

    func stop() {
        generation += 1
        receiveTask?.cancel()
        receiveTask = nil
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
    }

    private struct AckEvent: Encodable {
        let type = "ack"
        let messageId: String
    }

    func sendAck(_ messageId: String) async -> Bool {
        guard let socket else { return false }
        do {
            let data = try JSONEncoder().encode(AckEvent(messageId: messageId))
            try await socket.send(.string(String(decoding: data, as: UTF8.self)))
            return true
        } catch {
            return false
        }
    }

    private func receive(
        endpoint: PushEndpoint, generation current: Int,
        onState: (ConnectionState) -> Void, onEvent: (SocketEvent) -> Void
    ) async {
        guard let url = try? endpoint.webSocketURL() else {
            onState(.unconfigured)
            return
        }
        var delay = 1
        while current == generation && !Task.isCancelled {
            let channel = URLSession.shared.webSocketTask(with: url)
            channel.maximumMessageSize = 4 * 1024 * 1024
            socket = channel
            lastReply = .now
            channel.resume()
            let heartbeat = Task { [weak self] in await self?.sendHeartbeats(on: channel, generation: current) }
            do {
                while current == generation && !Task.isCancelled {
                    let frame = try await channel.receive()
                    guard current == generation && !Task.isCancelled else { break }
                    let data: Data
                    switch frame {
                    case .string(let text): data = Data(text.utf8)
                    case .data(let bytes): data = bytes
                    @unknown default: continue
                    }
                    guard let event = try? JSONDecoder().decode(SocketEvent.self, from: data) else { continue }
                    lastReply = .now
                    if case .connected = event {
                        delay = 1
                        onState(.online)
                    }
                    onEvent(event)
                }
            } catch {
                // A new transport session resumes after backoff.
            }
            heartbeat.cancel()
            channel.cancel(with: .goingAway, reason: nil)
            guard current == generation && !Task.isCancelled else { return }
            socket = nil
            onState(.reconnecting)
            try? await Task.sleep(for: .seconds(delay))
            delay = min(delay * 2, 30)
        }
    }

    private struct Heartbeat: Encodable {
        let type = "ping"
        let ts = Int(Date.now.timeIntervalSince1970 * 1000)
    }

    private func sendHeartbeats(on channel: URLSessionWebSocketTask, generation current: Int) async {
        do {
            while !Task.isCancelled {
                try await Task.sleep(for: .seconds(15))
                guard current == generation else { return }
                guard lastReply.duration(to: .now) < .seconds(40) else {
                    channel.cancel(with: .goingAway, reason: nil)
                    return
                }
                let data = try JSONEncoder().encode(Heartbeat())
                try await channel.send(.string(String(decoding: data, as: UTF8.self)))
            }
        } catch {
            if !Task.isCancelled { channel.cancel(with: .goingAway, reason: nil) }
        }
    }
}
