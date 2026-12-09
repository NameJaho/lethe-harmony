import type { IncomingMessage, ServerResponse } from "node:http";
import { bearerToken, tokenMatches } from "./auth.js";
import { PushDatabase } from "./db.js";
import type { HuaweiPush } from "./huawei-push.js";
import { isDeviceId, isPlatform } from "./models.js";
import type { ContentType, DeviceIdentity, Message, MessageQuery, NewMessage } from "./models.js";
import { RateLimiter } from "./rate-limit.js";
import { consoleCSS, consoleHTML, consoleJS } from "./web-ui.js";
import { addressedTo, WebSocketHub } from "./ws.js";

const VERSION = "0.1.0";
const MAX_BODY_BYTES = 512 * 1024;

class HttpError extends Error {
  constructor(readonly status: number, message: string) {
    super(message);
  }
}

interface RouteDependencies {
  db: PushDatabase;
  hub: WebSocketHub;
  secret: string;
  huawei: HuaweiPush | undefined;
  now: () => number;
  addresses: () => string[];
}

export function createRoutes({ db, hub, secret, huawei, now, addresses }: RouteDependencies) {
  const pairingCreateLimit = new RateLimiter(20, 60_000);
  const pairingClaimLimit = new RateLimiter(10, 600_000);

  async function route(request: IncomingMessage, response: ServerResponse): Promise<void> {
    response.setHeader("Cache-Control", "no-store");
    response.setHeader("X-Content-Type-Options", "nosniff");
    response.setHeader("Referrer-Policy", "no-referrer");
    const url = new URL(request.url ?? "/", "http://localhost");
    const path = url.pathname;
    const method = request.method;
    const instant = now();
    const time = new Date(instant).toISOString();
    const ip = request.socket.remoteAddress ?? "unknown";

    if (method === "GET" && path === "/") {
      response.setHeader("Content-Security-Policy",
        "default-src 'self'; connect-src 'self' ws: wss:; base-uri 'none'; frame-ancestors 'none'; form-action 'self'");
      return send(response, 200, consoleHTML, "text/html; charset=utf-8");
    }
    if (method === "GET" && path === "/console.css") return send(response, 200, consoleCSS, "text/css; charset=utf-8");
    if (method === "GET" && path === "/console.js") {
      return send(response, 200, consoleJS, "text/javascript; charset=utf-8");
    }
    if (method === "GET" && path === "/api/health") {
      return json(response, 200, {
        ok: true,
        version: VERSION,
        huaweiPushEnabled: huawei !== undefined,
        onlineDevices: hub.onlineIds().size,
        lanUrls: addresses(),
        serverTime: time,
      });
    }
    if (method === "POST" && path === "/api/pairing/claim") {
      limit(pairingClaimLimit, ip, instant, response);
      const payload = await body(request);
      if (typeof payload.code !== "string" || !/^\d{6}$/.test(payload.code)) {
        throw new HttpError(400, "请输入 6 位配对码");
      }
      const record = db.claimPairingCode(payload.code, identity(payload), new Date(now()).toISOString());
      if (!record) throw new HttpError(404, "配对码无效、已用或已过期");
      hub.publishDevices();
      return json(response, 200, { channelSecret: secret, device: hub.device(record) });
    }
    if (!path.startsWith("/api/")) throw new HttpError(404, "接口不存在");
    if (!tokenMatches(bearerToken(request.headers.authorization), secret)) {
      response.setHeader("WWW-Authenticate", "Bearer");
      throw new HttpError(401, "Channel Secret 无效");
    }
    if (method === "POST" && path === "/api/pairing") {
      limit(pairingCreateLimit, ip, instant, response);
      return json(response, 201, db.issuePairingCode(instant));
    }
    if (method === "GET" && path === "/api/devices") return json(response, 200, { devices: hub.devices() });
    if (method === "POST" && path === "/api/devices/register") {
      const record = db.registerDevice(identity(await body(request)), new Date(now()).toISOString());
      hub.publishDevices();
      return json(response, 200, { device: hub.device(record) });
    }
    if (method === "POST" && path === "/api/devices/push-token") {
      const payload = await body(request);
      const id = payload.deviceId ?? payload.id;
      if (!isDeviceId(id)) throw new HttpError(400, "deviceId 无效");
      if (payload.pushProvider !== undefined && payload.pushProvider !== "huawei") {
        throw new HttpError(400, "pushProvider 必须为 huawei");
      }
      const token = boundedText(payload.pushToken ?? payload.token, "pushToken", 4096);
      const record = db.setPushToken(id, token, new Date(now()).toISOString());
      if (!record) throw new HttpError(404, "请先注册 HarmonyOS 设备");
      hub.publishDevices();
      return json(response, 200, { device: hub.device(record) });
    }
    if (method === "GET" && path === "/api/messages") {
      return json(response, 200, { messages: db.listMessages(messageQuery(url.searchParams), time) });
    }
    if (method === "POST" && path === "/api/messages") {
      const payload = await body(request);
      const created = now();
      const message = db.createMessage(messageInput(payload, created, db), new Date(created).toISOString());
      const websocketDelivered = hub.publishMessage(message);
      const delivery = await deliverOffline(message, websocketDelivered, db, huawei);
      return json(response, 201, { message, delivery });
    }

    const match = path.match(/^\/api\/messages\/([a-zA-Z0-9._-]{1,128})(?:\/(ack|read))?$/);
    const id = match?.[1];
    if (id && method === "POST" && match?.[2] === "ack") {
      const receipt = hub.acknowledge(id);
      if (!receipt) throw new HttpError(404, "消息不存在或已过期");
      return json(response, 200, receipt);
    }
    if (id && method === "POST" && match?.[2] === "read") {
      const result = db.readMessage(id, time);
      if (result.kind === "burned") throw new HttpError(410, "这条消息已销毁");
      if (result.kind !== "read") throw new HttpError(404, "消息不存在或已过期");
      const { deliveredAt, readAt, burnedAt } = result.message;
      hub.broadcast({ type: "message:status", id, deliveredAt, readAt, burnedAt });
      return json(response, 200, { message: result.message });
    }
    if (id && method === "DELETE" && !match?.[2]) {
      if (!db.deleteMessage(id, time)) throw new HttpError(404, "消息不存在或已过期");
      hub.broadcast({ type: "message:deleted", id });
      response.writeHead(204).end();
      return;
    }
    throw new HttpError(404, "接口不存在");
  }

  return {
    handle(request: IncomingMessage, response: ServerResponse): void {
      void route(request, response).catch((error: unknown) => {
        if (response.destroyed || response.writableEnded) return;
        if (error instanceof HttpError) {
          json(response, error.status, { error: error.message });
        } else {
          console.error("Request failed", error);
          json(response, 500, { error: "服务器处理请求失败" });
        }
      });
    },
    cleanup(instant: number): void {
      pairingCreateLimit.cleanup(instant);
      pairingClaimLimit.cleanup(instant);
      for (const id of db.cleanup(new Date(instant).toISOString())) {
        hub.broadcast({ type: "message:deleted", id });
      }
    },
  };
}

function send(response: ServerResponse, status: number, payload: string, contentType: string): void {
  response.writeHead(status, { "Content-Type": contentType });
  response.end(payload);
}

function json(response: ServerResponse, status: number, payload: object): void {
  send(response, status, JSON.stringify(payload), "application/json; charset=utf-8");
}

function limit(limiter: RateLimiter, key: string, now: number, response: ServerResponse): void {
  const retryAfter = limiter.take(key, now);
  if (retryAfter === 0) return;
  response.setHeader("Retry-After", retryAfter);
  throw new HttpError(429, "请求过于频繁，请稍后重试");
}

async function body(request: IncomingMessage): Promise<Record<string, unknown>> {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const value of request.iterator({ destroyOnReturn: false })) {
    const chunk = Buffer.isBuffer(value) ? value : Buffer.from(value);
    size += chunk.length;
    if (size > MAX_BODY_BYTES) {
      request.resume();
      throw new HttpError(413, "请求体太大");
    }
    chunks.push(chunk);
  }
  let parsed: unknown;
  try {
    parsed = JSON.parse(Buffer.concat(chunks).toString("utf8"));
  } catch {
    throw new HttpError(400, "请求体需要是 JSON");
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    throw new HttpError(400, "请求体需要是 JSON 对象");
  }
  return parsed as Record<string, unknown>;
}

function boundedText(value: unknown, field: string, max: number): string {
  if (typeof value !== "string" || !value.trim() || value.length > max) {
    throw new HttpError(400, `${field} 需要包含 1–${max} 个字符`);
  }
  return value.trim();
}

function identity(payload: Record<string, unknown>): DeviceIdentity {
  const id = payload.deviceId ?? payload.id;
  if (!isDeviceId(id)) throw new HttpError(400, "deviceId 无效");
  if (!isPlatform(payload.platform)) throw new HttpError(400, "platform 无效");
  return { id, name: boundedText(payload.name, "name", 128), platform: payload.platform };
}

function optionalDevice(value: unknown, field: string): string | null {
  if (value === undefined || value === null) return null;
  if (!isDeviceId(value)) throw new HttpError(400, `${field} 无效`);
  return value;
}

function messageInput(payload: Record<string, unknown>, now: number, db: PushDatabase): NewMessage {
  const { content } = payload;
  if (typeof content !== "string" || !content.trim() || Buffer.byteLength(content) > 65_536) {
    throw new HttpError(400, "content 需要是非空字符串，最多 64 KiB");
  }
  const title = payload.title === undefined || payload.title === null || payload.title === ""
    ? null : boundedText(payload.title, "title", 200);
  const senderDeviceId = optionalDevice(payload.senderDeviceId, "senderDeviceId");
  const targetDeviceId = optionalDevice(payload.targetDeviceId, "targetDeviceId");
  if (targetDeviceId && !db.getDevice(targetDeviceId)) throw new HttpError(404, "目标设备尚未注册");
  const senderName = payload.senderName === undefined
    ? (senderDeviceId && db.getDevice(senderDeviceId)?.name) || "Mac"
    : boundedText(payload.senderName, "senderName", 128);
  const contentType = payload.contentType ?? classifyContent(content);
  if (contentType !== "text" && contentType !== "url") throw new HttpError(400, "contentType 无效");
  if (payload.burnAfterRead !== undefined && typeof payload.burnAfterRead !== "boolean") {
    throw new HttpError(400, "burnAfterRead 需要是布尔值");
  }
  return {
    title, content, contentType, senderDeviceId, senderName, targetDeviceId,
    burnAfterRead: payload.burnAfterRead === true, expiresAt: expiration(payload, now),
  };
}

function classifyContent(content: string): ContentType {
  const text = content.trim();
  if (/\s/.test(text)) return "text";
  try {
    return ["http:", "https:"].includes(new URL(text).protocol) ? "url" : "text";
  } catch {
    return "text";
  }
}

function expiration(payload: Record<string, unknown>, now: number): string | null {
  const { expiresAt, expiresInSeconds } = payload;
  if (expiresAt == null && expiresInSeconds == null) return null;
  if (expiresAt != null && expiresInSeconds != null) {
    throw new HttpError(400, "请只选择一种过期时间");
  }
  const timestamp = typeof expiresInSeconds === "number" && Number.isSafeInteger(expiresInSeconds)
    ? now + expiresInSeconds * 1000
    : typeof expiresAt === "string" ? Date.parse(expiresAt) : NaN;
  if (!Number.isFinite(timestamp) || timestamp <= now || timestamp > 253_402_300_799_999) {
    throw new HttpError(400, "过期时间需要晚于当前时间");
  }
  return new Date(timestamp).toISOString();
}

function messageQuery(params: URLSearchParams): MessageQuery {
  const afterSeq = Number(params.get("afterSeq") ?? "0");
  const limit = Number(params.get("limit") ?? "50");
  const order = params.get("order") ?? "asc";
  const includeBurned = params.get("includeBurned") ?? "false";
  const ids = params.get("ids")?.split(",");
  if (!Number.isSafeInteger(afterSeq) || afterSeq < 0 || !Number.isInteger(limit) || limit < 1 || limit > 200) {
    throw new HttpError(400, "afterSeq 需要是非负整数，limit 需要在 1–200 之间");
  }
  if (!["asc", "desc"].includes(order) || !["true", "false"].includes(includeBurned)) {
    throw new HttpError(400, "order 或 includeBurned 无效");
  }
  if (ids && (ids.length > 50 || !ids.every(isDeviceId))) {
    throw new HttpError(400, "ids 需要是最多 50 个逗号分隔的消息 ID");
  }
  return {
    afterSeq, limit, includeBurned: includeBurned === "true", descending: order === "desc",
    deviceId: optionalDevice(params.get("deviceId"), "deviceId") ?? undefined,
    senderDeviceId: optionalDevice(params.get("senderDeviceId"), "senderDeviceId") ?? undefined,
    ids,
  };
}

async function deliverOffline(
  message: Message,
  websocketDelivered: Set<string>,
  db: PushDatabase,
  huawei: HuaweiPush | undefined,
) {
  const delivery = {
    websocketDeliveredCount: websocketDelivered.size,
    huaweiPushAttempted: 0,
    huaweiPushSucceeded: 0,
    huaweiPushErrors: [] as string[],
  };
  if (!huawei) return delivery;
  const targets = new Map<string, string>();
  for (const device of db.listDevices()) {
    if (device.platform === "harmonyos" && device.pushToken && !websocketDelivered.has(device.id)
      && addressedTo(message, device.id)) {
      targets.set(device.pushToken, device.id);
    }
  }
  delivery.huaweiPushAttempted = targets.size;
  await Promise.all([...targets].map(async ([token, id]) => {
    try {
      await huawei.send(token, message);
      delivery.huaweiPushSucceeded++;
    } catch (error) {
      const reason = error instanceof Error ? error.message : "推送失败";
      delivery.huaweiPushErrors.push(`${id}: ${reason}`);
    }
  }));
  return delivery;
}
