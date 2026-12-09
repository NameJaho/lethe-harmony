import type { IncomingMessage } from "node:http";
import type { Duplex } from "node:stream";
import { WebSocket, WebSocketServer } from "ws";
import { tokenMatches } from "./auth.js";
import { PushDatabase } from "./db.js";
import { isDeviceId, isPlatform } from "./models.js";
import type { Device, DeviceIdentity, DeviceRecord, Message, ServerEvent } from "./models.js";

interface Session {
  deviceId: string;
  alive: boolean;
}

export function addressedTo(message: Message, deviceId: string): boolean {
  return message.senderDeviceId !== deviceId && (message.targetDeviceId === null || message.targetDeviceId === deviceId);
}

export class WebSocketHub {
  private readonly wss = new WebSocketServer({ noServer: true, maxPayload: 4096 });
  private readonly sessions = new Map<WebSocket, Session>();
  private readonly heartbeat: NodeJS.Timeout;
  private stopping = false;

  constructor(
    private readonly db: PushDatabase,
    private readonly secret: string,
    private readonly now: () => number,
  ) {
    this.heartbeat = setInterval(() => this.checkConnections(), 30_000).unref();
  }

  upgrade(request: IncomingMessage, socket: Duplex, head: Buffer): void {
    const url = new URL(request.url ?? "/", "http://localhost");
    if (url.pathname !== "/ws") return this.reject(socket, "404 Not Found");
    if (this.stopping) return this.reject(socket, "503 Service Unavailable");
    if (!tokenMatches(url.searchParams.get("token"), this.secret)) {
      return this.reject(socket, "401 Unauthorized");
    }
    const id = url.searchParams.get("deviceId");
    const platform = url.searchParams.get("platform");
    const suppliedName = url.searchParams.get("name");
    if (!isDeviceId(id) || !isPlatform(platform) || (suppliedName !== null && !suppliedName.trim())) {
      return this.reject(socket, "400 Bad Request");
    }
    const name = suppliedName?.trim() ?? this.db.getDevice(id)?.name ?? platform;
    if (name.length > 128) return this.reject(socket, "400 Bad Request");
    const identity: DeviceIdentity = { id, name, platform };
    this.wss.handleUpgrade(request, socket, head, (ws) => this.addSession(ws, identity));
  }

  onlineIds(): Set<string> {
    const ids = new Set<string>();
    for (const [socket, session] of this.sessions) {
      if (socket.readyState === WebSocket.OPEN) ids.add(session.deviceId);
    }
    return ids;
  }

  device(record: DeviceRecord, online = this.onlineIds()): Device {
    const { id, name, platform, pushProvider, lastSeenAt, createdAt } = record;
    return { id, name, platform, pushProvider, lastSeenAt, createdAt, online: online.has(id) };
  }

  devices(): Device[] {
    const online = this.onlineIds();
    return this.db.listDevices().map((device) => this.device(device, online));
  }

  publishDevices(): void {
    this.broadcast({ type: "devices:updated", devices: this.devices() });
  }

  publishMessage(message: Message): Set<string> {
    const deliveredTo = new Set<string>();
    const event = JSON.stringify({ type: "message:new", message } satisfies ServerEvent);
    for (const [socket, session] of this.sessions) {
      if (addressedTo(message, session.deviceId) && this.send(socket, event)) {
        deliveredTo.add(session.deviceId);
      }
    }
    return deliveredTo;
  }

  acknowledge(id: string) {
    const receipt = this.db.acknowledge(id, this.timestamp());
    if (receipt) this.broadcast({ type: "message:status", ...receipt });
    return receipt;
  }

  broadcast(event: ServerEvent): void {
    const json = JSON.stringify(event);
    for (const socket of this.sessions.keys()) this.send(socket, json);
  }

  close(): void {
    this.stopping = true;
    clearInterval(this.heartbeat);
    for (const socket of this.sessions.keys()) socket.terminate();
    this.sessions.clear();
    this.wss.close();
  }

  private addSession(socket: WebSocket, identity: DeviceIdentity): void {
    socket.on("error", () => socket.terminate());
    try {
      this.db.registerDevice(identity, this.timestamp());
    } catch {
      socket.close(1011, "Could not register device");
      return;
    }
    const session: Session = { deviceId: identity.id, alive: true };
    this.sessions.set(socket, session);
    socket.on("pong", () => { session.alive = true; });
    socket.on("message", (data, binary) => {
      if (binary || this.stopping) return;
      try {
        const event: unknown = JSON.parse(data.toString());
        if (!event || typeof event !== "object" || !("type" in event)) return;
        if (event.type === "ping" && "ts" in event && typeof event.ts === "number") {
          session.alive = true;
          this.db.touchDevice(identity.id, this.timestamp());
          this.send(socket, JSON.stringify({ type: "pong", ts: event.ts } satisfies ServerEvent));
        }
        if (event.type === "ack" && "messageId" in event && isDeviceId(event.messageId)) {
          this.acknowledge(event.messageId);
        }
      } catch {
        // Malformed client events do not interrupt the connection.
      }
    });
    socket.once("close", () => {
      this.sessions.delete(socket);
      if (this.stopping) return;
      this.db.touchDevice(identity.id, this.timestamp());
      this.publishDevices();
    });
    this.send(socket, JSON.stringify({
      type: "connected", deviceId: identity.id, latestSeq: this.db.latestSeq(), devices: this.devices(),
    } satisfies ServerEvent));
    this.publishDevices();
  }

  private checkConnections(): void {
    for (const [socket, session] of this.sessions) {
      if (!session.alive) {
        socket.terminate();
      } else if (socket.readyState === WebSocket.OPEN) {
        session.alive = false;
        socket.ping();
      }
    }
  }

  private send(socket: WebSocket, json: string): boolean {
    if (socket.readyState !== WebSocket.OPEN) return false;
    if (socket.bufferedAmount > 1024 * 1024) {
      socket.terminate();
      return false;
    }
    socket.send(json);
    return true;
  }

  private reject(socket: Duplex, status: string): void {
    socket.end(`HTTP/1.1 ${status}\r\nConnection: close\r\nContent-Length: 0\r\n\r\n`);
  }

  private timestamp(): string {
    return new Date(this.now()).toISOString();
  }
}
