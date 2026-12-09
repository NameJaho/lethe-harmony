import assert from "node:assert/strict";
import { constants, generateKeyPairSync, verify } from "node:crypto";
import { EventEmitter, once } from "node:events";
import { mkdtempSync, rmSync } from "node:fs";
import { createServer } from "node:http";
import type { IncomingHttpHeaders } from "node:http";
import type { AddressInfo } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { DatabaseSync } from "node:sqlite";
import { Script } from "node:vm";
import test from "node:test";
import type { TestContext } from "node:test";
import { WebSocket } from "ws";
import type { Config } from "../src/config.js";
import { HuaweiPush, loadServiceAccount } from "../src/huawei-push.js";
import { createPushServer } from "../src/index.js";
import type { Device, Message, PairingCode, Receipt, ServerEvent } from "../src/models.js";

const secret = "test-channel-secret";
const phone = { deviceId: "phone-1", name: "测试手机", platform: "harmonyos" };
const mac = { deviceId: "mac-1", name: "测试 Mac", platform: "macos" };
const baseTime = Date.parse("2025-01-01T12:00:00.000Z");

interface CreateResult {
  message: Message;
  delivery: {
    websocketDeliveredCount: number;
    huaweiPushAttempted: number;
    huaweiPushSucceeded: number;
    huaweiPushErrors: string[];
  };
}

class SocketProbe {
  private readonly events: ServerEvent[] = [];
  private readonly signal = new EventEmitter();
  readonly socket: WebSocket;

  constructor(url: URL) {
    this.socket = new WebSocket(url);
    this.socket.on("message", (data) => {
      this.events.push(JSON.parse(data.toString()) as ServerEvent);
      this.signal.emit("event");
    });
    this.socket.on("error", () => null);
  }

  async event<T extends ServerEvent["type"]>(
    type: T, matches: (event: Extract<ServerEvent, { type: T }>) => boolean = () => true,
  ): Promise<Extract<ServerEvent, { type: T }>> {
    const timeout = AbortSignal.timeout(3000);
    for (;;) {
      const event = this.events.find((event): event is Extract<ServerEvent, { type: T }> =>
        event.type === type && matches(event as Extract<ServerEvent, { type: T }>));
      if (event) return event;
      await once(this.signal, "event", { signal: timeout });
    }
  }

  send(event: { type: string; messageId?: string; ts?: number }): void {
    this.socket.send(JSON.stringify(event));
  }

  async close(): Promise<void> {
    if (this.socket.readyState === WebSocket.CLOSED) return;
    const closed = once(this.socket, "close");
    this.socket.close();
    await closed;
  }
}

async function fixture(t: TestContext, overrides: Partial<Config> = {}, huawei?: HuaweiPush) {
  const directory = mkdtempSync(join(tmpdir(), "lethe-push-test-"));
  const dbPath = join(directory, "push.sqlite");
  const config: Config = {
    port: 0, host: "127.0.0.1", dbPath, channelSecret: secret,
    huaweiPushEnabled: false, cleanupIntervalMs: 25, ...overrides,
  };
  let instant = baseTime;
  const app = createPushServer({ config, huawei, now: () => instant });
  t.after(async () => {
    await app.close();
    rmSync(directory, { recursive: true, force: true });
  });
  const port = await app.listen();
  const base = `http://127.0.0.1:${port}`;

  function request(path: string, method = "GET", payload?: object, token: string | null = app.secret) {
    return fetch(base + path, {
      method,
      headers: {
        ...(token === null ? {} : { authorization: `Bearer ${token}` }),
        ...(payload ? { "content-type": "application/json" } : {}),
      },
      body: payload ? JSON.stringify(payload) : undefined,
    });
  }

  async function json<T>(path: string, method = "GET", payload?: object, expected = 200, token?: string | null) {
    const response = await request(path, method, payload, token);
    const result: unknown = await response.json();
    assert.equal(response.status, expected, JSON.stringify(result));
    return result as T;
  }

  function wsUrl(identity: typeof phone, token = app.secret): URL {
    const url = new URL(`ws://127.0.0.1:${port}/ws`);
    url.search = new URLSearchParams({ ...identity, token }).toString();
    return url;
  }

  return {
    app, config, dbPath, request, json, wsUrl, advance: (ms: number) => { instant += ms; },
    async connect(identity: typeof phone = phone) {
      const ws = new SocketProbe(wsUrl(identity));
      await ws.event("connected");
      return ws;
    },
    create(payload: object = {}) {
      return json<CreateResult>("/api/messages", "POST", {
        content: "你好，测试", senderDeviceId: mac.deviceId, senderName: mac.name, ...payload,
      }, 201);
    },
    async messages(query = "") {
      return (await json<{ messages: Message[] }>(`/api/messages${query}`)).messages;
    },
  };
}

test("health, built-in console and persistent secret in SQLite WAL", async (t) => {
  const f = await fixture(t, { channelSecret: "" });
  const health = await f.json<{
    ok: boolean; version: string; huaweiPushEnabled: boolean; onlineDevices: number; lanUrls: string[]; serverTime: string;
  }>("/api/health", "GET", undefined, 200, null);
  assert.deepEqual(health, {
    ok: true, version: "0.1.0", huaweiPushEnabled: false, onlineDevices: 0, lanUrls: [],
    serverTime: new Date(baseTime).toISOString(),
  });
  const html = await f.request("/", "GET", undefined, null);
  assert.equal(html.status, 200);
  assert.match(html.headers.get("content-type") ?? "", /^text\/html/);
  assert.match(await html.text(), /Lethe Push[\s\S]+生成配对码/);
  const js = await f.request("/console.js", "GET", undefined, null);
  assert.equal(js.status, 200);
  new Script(await js.text());
  const css = await f.request("/console.css", "GET", undefined, null);
  assert.equal(css.status, 200);
  assert.match(await css.text(), /#176F54/);
  assert.match(f.app.secret, /^[A-Za-z0-9_-]{43}$/);
  await f.app.close();
  const check = new DatabaseSync(f.dbPath);
  assert.equal(check.prepare("PRAGMA journal_mode").get()?.journal_mode, "wal");
  assert.equal(check.prepare("SELECT value FROM app_meta WHERE key = 'channel_secret'").get()?.value, f.app.secret);
  check.close();
  const restarted = createPushServer({ config: f.config });
  assert.equal(restarted.secret, f.app.secret);
  await restarted.close();
});

test("Bearer auth and wrong WebSocket tokens are rejected", async (t) => {
  const f = await fixture(t);
  for (const token of [null, "wrong", "test-channel-secreu"]) {
    const response = await f.request("/api/devices", "GET", undefined, token);
    assert.equal(response.status, 401);
    assert.equal(response.headers.get("www-authenticate"), "Bearer");
    assert.equal(typeof (await response.json()).error, "string");
  }
  const ws = new WebSocket(f.wsUrl(phone, "wrong"));
  ws.on("error", () => null);
  const [error] = await once(ws, "error", { signal: AbortSignal.timeout(3000) });
  assert.match(String(error), /401/);
});

test("six-digit pairing codes expire, can be used once, and are limited", async (t) => {
  const f = await fixture(t);
  const issue = () => f.json<PairingCode>("/api/pairing", "POST", undefined, 201);
  const pair = await issue();
  assert.match(pair.code, /^\d{6}$/);
  assert.equal(Date.parse(pair.expiresAt) - baseTime, 600_000);
  const attempts = await Promise.all([
    f.request("/api/pairing/claim", "POST", { code: pair.code, ...phone }, null),
    f.request("/api/pairing/claim", "POST", { code: pair.code, ...phone, deviceId: "another-phone" }, null),
  ]);
  assert.deepEqual(attempts.map((response) => response.status).sort(), [200, 404]);
  const winner = attempts.find((response) => response.ok);
  assert.ok(winner);
  const claim = await winner.json() as { channelSecret: string; device: Device };
  assert.equal(claim.channelSecret, secret);
  assert.equal(claim.device.platform, "harmonyos");
  assert.equal(claim.device.online, false);
  assert.equal((await f.json<{ devices: Device[] }>("/api/devices")).devices.length, 1);
  const expired = await issue();
  f.advance(600_000);
  for (let n = 0; n < 10; n++) {
    await f.json("/api/pairing/claim", "POST", { code: expired.code, ...phone }, 404, null);
  }
  const limited = await f.request("/api/pairing/claim", "POST", { code: expired.code, ...phone }, null);
  assert.equal(limited.status, 429);
  assert.equal(limited.headers.get("retry-after"), "600");
  for (let n = 0; n < 20; n++) await issue();
  await f.json("/api/pairing", "POST", undefined, 429);
});

test("device registration, live online presence, heartbeat and token registration", async (t) => {
  const f = await fixture(t);
  const { device } = await f.json<{ device: Device }>("/api/devices/register", "POST", phone);
  assert.equal(device.online, false);
  const desktop = await f.connect(mac);
  const mobile = await f.connect();
  const { devices } = await desktop.event("devices:updated", (event) => event.devices.some((row) => row.id === phone.deviceId && row.online));
  assert.equal(devices.filter((row) => row.online).length, 2);
  mobile.send({ type: "ping", ts: 97 });
  assert.equal((await mobile.event("pong")).ts, 97);
  const registered = await f.json<{ device: Device }>("/api/devices/push-token", "POST", {
    deviceId: phone.deviceId, pushToken: "fake-huawei-token", pushProvider: "huawei",
  });
  assert.equal(registered.device.pushProvider, "huawei");
  assert.equal(registered.device.online, true);
  assert.ok(!("pushToken" in registered.device));
  await mobile.close();
  await desktop.event("devices:updated", (event) => event.devices.some((row) => row.id === phone.deviceId && !row.online));
  assert.equal((await f.json<{ onlineDevices: number }>("/api/health")).onlineDevices, 1);
});

test("targeted message over WebSocket, delivery ACK, read receipt and deletion", async (t) => {
  const f = await fixture(t);
  const desktop = await f.connect(mac);
  const mobile = await f.connect();
  await f.connect({ deviceId: "web-1", name: "另一设备", platform: "web" });
  const { message, delivery } = await f.create({ title: "链接", content: "https://example.com/", targetDeviceId: phone.deviceId });
  assert.deepEqual(delivery, {
    websocketDeliveredCount: 1, huaweiPushAttempted: 0, huaweiPushSucceeded: 0, huaweiPushErrors: [],
  });
  assert.equal(message.contentType, "url");
  assert.deepEqual((await mobile.event("message:new")).message, message);
  mobile.send({ type: "ack", messageId: message.id });
  const ack = await desktop.event("message:status", (event) => Boolean(event.deliveredAt));
  assert.equal(ack.id, message.id);
  assert.equal(ack.readAt, null);
  f.advance(1000);
  const repeated = await f.json<Receipt>(`/api/messages/${message.id}/ack`, "POST");
  assert.equal(repeated.deliveredAt, ack.deliveredAt);
  const { message: read } = await f.json<{ message: Message }>(`/api/messages/${message.id}/read`, "POST");
  assert.equal(read.content, message.content);
  assert.ok(read.readAt);
  assert.equal((await desktop.event("message:status", (event) => event.readAt !== null)).readAt, read.readAt);
  assert.equal((await f.request(`/api/messages/${message.id}`, "DELETE")).status, 204);
  assert.equal((await mobile.event("message:deleted")).id, message.id);
  assert.deepEqual(await f.messages(), []);
});

test("offline incremental sync pages preserve sequence gaps and address filters", async (t) => {
  const f = await fixture(t);
  await f.json("/api/devices/register", "POST", phone);
  await f.json("/api/devices/register", "POST", { ...phone, deviceId: "other" });
  const { message: old } = await f.create();
  await f.create({ targetDeviceId: "other" });
  const { message: offline } = await f.create({ content: "关掉应用时收到", targetDeviceId: phone.deviceId });
  const { message: broadcast } = await f.create({ content: "广播" });
  const mobile = await f.connect();
  assert.equal((await mobile.event("connected")).latestSeq, broadcast.seq);
  const firstPage = await f.messages(`?deviceId=${phone.deviceId}&afterSeq=${old.seq}&limit=1`);
  assert.deepEqual(firstPage.map((message) => message.id), [offline.id]);
  const secondPage = await f.messages(`?deviceId=${phone.deviceId}&afterSeq=${offline.seq}`);
  assert.deepEqual(secondPage.map((message) => message.id), [broadcast.id]);
  assert.equal((await f.messages(`?senderDeviceId=${mac.deviceId}&order=desc&limit=1`))[0]?.id, broadcast.id);
  await f.request(`/api/messages/${old.id}`, "DELETE");
  const reconciled = await f.messages(`?deviceId=${phone.deviceId}&includeBurned=true&ids=${old.id},${offline.id},${broadcast.id}`);
  assert.deepEqual(reconciled.map((message) => message.id), [offline.id, broadcast.id]);
});

test("burn-after-read is redacted over REST and WS, returned once, and wiped atomically", async (t) => {
  const f = await fixture(t);
  const mobile = await f.connect();
  const plaintext = "不要出现在列表和通知里的内容";
  const { message } = await f.create({ content: plaintext, burnAfterRead: true });
  for (const locked of [message, (await f.messages())[0], (await mobile.event("message:new")).message]) {
    assert.equal(locked?.locked, true);
    assert.equal(locked?.content, "");
    assert.equal(locked?.readAt, null);
  }
  const path = `/api/messages/${message.id}/read`;
  const attempts = await Promise.all([f.request(path, "POST"), f.request(path, "POST")]);
  assert.deepEqual(attempts.map((r) => r.status).sort(), [200, 410]);
  const successful = attempts.find((response) => response.ok);
  assert.ok(successful);
  const { message: unlocked } = await successful.json() as { message: Message };
  assert.equal(unlocked.content, plaintext);
  assert.equal(unlocked.locked, false);
  assert.ok(unlocked.burnedAt);
  assert.equal((await mobile.event("message:status", (event) => Boolean(event.burnedAt))).burnedAt, unlocked.burnedAt);
  assert.deepEqual(await f.messages(), []);
  const [burned] = await f.messages("?includeBurned=true");
  assert.equal(burned?.content, "");
  assert.equal(burned?.locked, false);
  assert.equal(burned?.burnedAt, unlocked.burnedAt);
  const db = new DatabaseSync(f.dbPath, { readOnly: true });
  try {
    assert.equal(db.prepare("SELECT content FROM messages WHERE id = ?").get(message.id)?.content, "");
  } finally {
    db.close();
  }
});

test("TTL immediately hides expired messages and cleanup deletes their rows", async (t) => {
  const f = await fixture(t);
  const mobile = await f.connect();
  const { message } = await f.create({ expiresInSeconds: 1 });
  assert.equal(Date.parse(message.expiresAt ?? "") - baseTime, 1000);
  assert.equal((await f.messages()).length, 1);
  f.advance(1000);
  assert.deepEqual(await f.messages(), []);
  await f.json(`/api/messages/${message.id}/read`, "POST", undefined, 404);
  assert.equal((await mobile.event("message:deleted")).id, message.id);
  const db = new DatabaseSync(f.dbPath, { readOnly: true });
  try {
    assert.deepEqual(db.prepare("SELECT id FROM messages WHERE id = ?").all(message.id), []);
  } finally {
    db.close();
  }
});

test("Huawei V3 offline requests use cached PS256 service-account JWT and locked payload", async (t) => {
  const requests: { path: string | undefined; method: string | undefined; headers: IncomingHttpHeaders; body: unknown }[] = [];
  const mock = createServer(async (request, response) => {
    const chunks: Buffer[] = [];
    for await (const chunk of request) chunks.push(chunk);
    requests.push({
      path: request.url, method: request.method, headers: request.headers,
      body: JSON.parse(Buffer.concat(chunks).toString("utf8")),
    });
    const code = requests.length === 3 ? "80300007" : "80000000";
    response.writeHead(200, { "Content-Type": "application/json" }).end(JSON.stringify({ code, requestId: "mock" }));
  });
  mock.listen(0, "127.0.0.1");
  await once(mock, "listening");
  t.after(() => new Promise<void>((done) => mock.close(() => done())));
  const { privateKey, publicKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
  const account = loadServiceAccount(JSON.stringify({
    project_id: "test-project", key_id: "key-one", sub_account: "push-service",
    private_key: privateKey.export({ type: "pkcs8", format: "pem" }),
  }));
  let now = baseTime;
  const huawei = new HuaweiPush(account, { now: () => now, baseUrl: `http://127.0.0.1:${(mock.address() as AddressInfo).port}` });
  const f = await fixture(t, { huaweiPushEnabled: true }, huawei);
  await f.json("/api/devices/register", "POST", phone);
  await f.json("/api/devices/push-token", "POST", { deviceId: phone.deviceId, pushToken: "test-push-token" });
  const { message, delivery } = await f.create({ title: "测试阅后即焚", burnAfterRead: true, expiresInSeconds: 600 });
  assert.deepEqual(delivery, {
    websocketDeliveredCount: 0, huaweiPushAttempted: 1, huaweiPushSucceeded: 1, huaweiPushErrors: [],
  });
  const first = requests[0];
  assert.ok(first);
  assert.equal(first.path, "/v3/test-project/messages:send");
  assert.equal(first.method, "POST");
  assert.equal(first.headers["push-type"], "0");
  assert.equal(first.headers["content-type"], "application/json");
  assert.deepEqual(first.body, {
    target: { token: ["test-push-token"] },
    pushOptions: { ttl: 600 },
    payload: { notification: {
      category: "MARKETING", title: "测试阅后即焚", body: "收到一条阅后即焚消息，打开 Lethe Push 查看。",
      appMessageId: message.id, clickAction: { actionType: 0, data: { messageId: message.id } },
    } },
  });
  const [header, claims, signature] = (first.headers.authorization ?? "").replace(/^Bearer /, "").split(".");
  assert.ok(header && claims && signature);
  assert.deepEqual(JSON.parse(Buffer.from(header, "base64url").toString()), { alg: "PS256", typ: "JWT", kid: "key-one" });
  assert.deepEqual(JSON.parse(Buffer.from(claims, "base64url").toString()), {
    aud: "https://oauth-login.cloud.huawei.com/oauth2/v3/token",
    iss: "push-service", iat: baseTime / 1000, exp: baseTime / 1000 + 3600,
  });
  assert.ok(verify("sha256", Buffer.from(`${header}.${claims}`), {
    key: publicKey, padding: constants.RSA_PKCS1_PSS_PADDING, saltLength: 32,
  }, Buffer.from(signature, "base64url")));
  const { delivery: second } = await f.create({ content: "发送成功" });
  assert.equal(second.huaweiPushSucceeded, 1);
  assert.equal(requests[1]?.headers.authorization, first.headers.authorization);
  now += 3_550_000;
  const { delivery: bounced } = await f.create();
  assert.equal(bounced.huaweiPushSucceeded, 0);
  assert.match(bounced.huaweiPushErrors[0] ?? "", /80300007/);
  assert.notEqual(requests[2]?.headers.authorization, first.headers.authorization);
  await f.connect();
  const { delivery: online } = await f.create();
  assert.equal(online.huaweiPushAttempted, 0);
  assert.equal(online.websocketDeliveredCount, 1);
  assert.equal(requests.length, 3);
});
