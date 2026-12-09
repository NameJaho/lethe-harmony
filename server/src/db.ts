import { randomBytes, randomInt, randomUUID } from "node:crypto";
import { mkdirSync } from "node:fs";
import { dirname } from "node:path";
import { DatabaseSync } from "node:sqlite";
import type { SQLInputValue } from "node:sqlite";
import type { DeviceIdentity, DeviceRecord, Message, MessageQuery, NewMessage, PairingCode, Receipt } from "./models.js";

type MessageRow = Omit<Message, "locked" | "burnAfterRead"> & { burnAfterRead: number };

function messageView(row: MessageRow): Message {
  const burnAfterRead = row.burnAfterRead === 1;
  return {
    ...row,
    burnAfterRead,
    content: burnAfterRead ? "" : row.content,
    locked: burnAfterRead && row.burnedAt === null,
  };
}

export type ReadResult =
  | { kind: "missing" | "burned" }
  | { kind: "read"; message: Message };

export class PushDatabase {
  private readonly db: DatabaseSync;

  constructor(path: string) {
    if (path !== ":memory:") mkdirSync(dirname(path), { recursive: true });
    this.db = new DatabaseSync(path);
    this.db.exec(`
      PRAGMA busy_timeout = 5000;
      PRAGMA journal_mode = WAL;
      PRAGMA secure_delete = ON;
      CREATE TABLE IF NOT EXISTS app_meta (
        key TEXT PRIMARY KEY, value TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS devices (
        id TEXT PRIMARY KEY, name TEXT NOT NULL, platform TEXT NOT NULL,
        pushToken TEXT, pushProvider TEXT, lastSeenAt TEXT NOT NULL, createdAt TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS messages (
        seq INTEGER PRIMARY KEY AUTOINCREMENT, id TEXT UNIQUE NOT NULL,
        title TEXT, content TEXT NOT NULL, contentType TEXT NOT NULL DEFAULT 'text',
        senderDeviceId TEXT, senderName TEXT NOT NULL DEFAULT 'Mac', targetDeviceId TEXT,
        burnAfterRead INTEGER NOT NULL DEFAULT 0, expiresAt TEXT, deliveredAt TEXT,
        readAt TEXT, burnedAt TEXT, createdAt TEXT NOT NULL
      );
      CREATE TABLE IF NOT EXISTS pairing_codes (
        code TEXT PRIMARY KEY, expiresAt TEXT NOT NULL, usedAt TEXT, createdAt TEXT NOT NULL
      );
      CREATE INDEX IF NOT EXISTS messages_expiry ON messages(expiresAt) WHERE expiresAt IS NOT NULL;
      CREATE INDEX IF NOT EXISTS messages_sender_seq ON messages(senderDeviceId, seq);
    `);
  }

  close(): void {
    this.db.close();
  }

  channelSecret(): string {
    return this.transaction(() => {
      const stored = this.db.prepare("SELECT value FROM app_meta WHERE key = 'channel_secret'").get();
      if (typeof stored?.value === "string") return stored.value;
      const generated = randomBytes(32).toString("base64url");
      this.db.prepare("INSERT INTO app_meta (key, value) VALUES ('channel_secret', ?)").run(generated);
      return generated;
    });
  }

  issuePairingCode(nowMs: number): PairingCode {
    const createdAt = new Date(nowMs).toISOString();
    const expiresAt = new Date(nowMs + 600_000).toISOString();
    const insert = this.db.prepare(`
      INSERT INTO pairing_codes (code, expiresAt, createdAt) VALUES (?, ?, ?)
      ON CONFLICT(code) DO NOTHING
    `);
    for (let attempt = 0; attempt < 16; attempt++) {
      const code = randomInt(1_000_000).toString().padStart(6, "0");
      if (insert.run(code, expiresAt, createdAt).changes === 1) return { code, expiresAt };
    }
    throw new Error("Unable to allocate a pairing code");
  }

  claimPairingCode(code: string, identity: DeviceIdentity, now: string): DeviceRecord | undefined {
    return this.transaction(() => {
      const changed = this.db.prepare(`
        UPDATE pairing_codes SET usedAt = ? WHERE code = ? AND usedAt IS NULL AND expiresAt > ?
      `).run(now, code, now).changes;
      return changed === 1 ? this.registerDevice(identity, now) : undefined;
    });
  }

  registerDevice(identity: DeviceIdentity, now: string): DeviceRecord {
    return this.db.prepare(`
      INSERT INTO devices (id, name, platform, lastSeenAt, createdAt) VALUES (?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        name = excluded.name, platform = excluded.platform, lastSeenAt = excluded.lastSeenAt,
        pushToken = CASE WHEN devices.platform = excluded.platform THEN devices.pushToken END,
        pushProvider = CASE WHEN devices.platform = excluded.platform THEN devices.pushProvider END
      RETURNING *
    `).get(identity.id, identity.name, identity.platform, now, now) as unknown as DeviceRecord;
  }

  getDevice(id: string): DeviceRecord | undefined {
    return this.db.prepare("SELECT * FROM devices WHERE id = ?").all(id)[0] as unknown as DeviceRecord | undefined;
  }

  listDevices(): DeviceRecord[] {
    return this.db.prepare("SELECT * FROM devices ORDER BY lastSeenAt DESC, id").all() as unknown as DeviceRecord[];
  }

  touchDevice(id: string, now: string): void {
    this.db.prepare("UPDATE devices SET lastSeenAt = ? WHERE id = ?").run(now, id);
  }

  setPushToken(id: string, token: string, now: string): DeviceRecord | undefined {
    return this.db.prepare(`
      UPDATE devices SET pushToken = ?, pushProvider = 'huawei', lastSeenAt = ?
      WHERE id = ? AND platform = 'harmonyos' RETURNING *
    `).all(token, now, id)[0] as unknown as DeviceRecord | undefined;
  }

  createMessage(input: NewMessage, now: string): Message {
    const row = this.db.prepare(`
      INSERT INTO messages (id, title, content, contentType, senderDeviceId, senderName,
        targetDeviceId, burnAfterRead, expiresAt, createdAt)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?) RETURNING *
    `).get(
      randomUUID(), input.title, input.content, input.contentType, input.senderDeviceId,
      input.senderName, input.targetDeviceId, Number(input.burnAfterRead), input.expiresAt, now,
    ) as unknown as MessageRow;
    return messageView(row);
  }

  listMessages(query: MessageQuery, now: string): Message[] {
    const conditions = ["seq > ?", "(expiresAt IS NULL OR expiresAt > ?)"];
    const values: SQLInputValue[] = [query.afterSeq, now];
    if (!query.includeBurned) conditions.push("burnedAt IS NULL");
    if (query.deviceId) {
      conditions.push("(targetDeviceId IS NULL OR targetDeviceId = ?)", "(senderDeviceId IS NULL OR senderDeviceId <> ?)");
      values.push(query.deviceId, query.deviceId);
    }
    if (query.senderDeviceId) {
      conditions.push("senderDeviceId = ?");
      values.push(query.senderDeviceId);
    }
    if (query.ids) {
      conditions.push(`id IN (${query.ids.map(() => "?").join(", ")})`);
      values.push(...query.ids);
    }
    const order = query.descending ? "DESC" : "ASC";
    const rows = this.db.prepare(`
      SELECT * FROM messages WHERE ${conditions.join(" AND ")} ORDER BY seq ${order} LIMIT ?
    `).all(...values, query.limit) as unknown as MessageRow[];
    return rows.map(messageView);
  }

  latestSeq(): number {
    const row = this.db.prepare("SELECT seq FROM sqlite_sequence WHERE name = 'messages'").get();
    return Number(row?.seq ?? 0);
  }

  acknowledge(id: string, now: string): Receipt | undefined {
    return this.db.prepare(`
      UPDATE messages SET deliveredAt = COALESCE(deliveredAt, ?)
      WHERE id = ? AND (expiresAt IS NULL OR expiresAt > ?)
      RETURNING id, deliveredAt, readAt, burnedAt
    `).all(now, id, now)[0] as unknown as Receipt | undefined;
  }

  readMessage(id: string, now: string): ReadResult {
    return this.transaction(() => {
      const before = this.db.prepare(`
        SELECT * FROM messages WHERE id = ? AND (expiresAt IS NULL OR expiresAt > ?)
      `).all(id, now)[0] as unknown as MessageRow | undefined;
      if (!before) return { kind: "missing" };
      if (before.burnedAt !== null) return { kind: "burned" };
      const after = this.db.prepare(`
        UPDATE messages SET
          deliveredAt = COALESCE(deliveredAt, ?),
          readAt = COALESCE(readAt, ?),
          burnedAt = CASE WHEN burnAfterRead = 1 THEN ? END,
          content = CASE WHEN burnAfterRead = 1 THEN '' ELSE content END
        WHERE id = ? RETURNING *
      `).get(now, now, now, id) as unknown as MessageRow;
      return { kind: "read", message: { ...messageView(after), content: before.content, locked: false } };
    });
  }

  deleteMessage(id: string, now: string): boolean {
    return this.db.prepare(`
      DELETE FROM messages WHERE id = ? AND (expiresAt IS NULL OR expiresAt > ?)
    `).run(id, now).changes === 1;
  }

  cleanup(now: string): string[] {
    this.db.prepare("DELETE FROM pairing_codes WHERE expiresAt <= ?").run(now);
    return this.db.prepare("DELETE FROM messages WHERE expiresAt <= ? RETURNING id")
      .all(now).map((row) => String(row.id));
  }

  private transaction<T>(action: () => T): T {
    this.db.exec("BEGIN IMMEDIATE");
    try {
      const result = action();
      this.db.exec("COMMIT");
      return result;
    } catch (error) {
      this.db.exec("ROLLBACK");
      throw error;
    }
  }
}
