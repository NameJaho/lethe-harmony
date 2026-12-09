export type Platform = "macos" | "harmonyos" | "web";
export type ContentType = "text" | "url";

export function isPlatform(value: unknown): value is Platform {
  return value === "macos" || value === "harmonyos" || value === "web";
}

export function isDeviceId(value: unknown): value is string {
  return typeof value === "string" && /^[A-Za-z0-9._-]{1,128}$/.test(value);
}

export interface DeviceIdentity {
  id: string;
  name: string;
  platform: Platform;
}

export interface DeviceRecord extends DeviceIdentity {
  pushToken: string | null;
  pushProvider: string | null;
  lastSeenAt: string;
  createdAt: string;
}

export interface Device extends DeviceIdentity {
  pushProvider: string | null;
  lastSeenAt: string;
  createdAt: string;
  online: boolean;
}

export interface NewMessage {
  title: string | null;
  content: string;
  contentType: ContentType;
  senderDeviceId: string | null;
  senderName: string;
  targetDeviceId: string | null;
  burnAfterRead: boolean;
  expiresAt: string | null;
}

export interface Receipt {
  id: string;
  deliveredAt: string | null;
  readAt: string | null;
  burnedAt: string | null;
}

export interface Message extends NewMessage, Receipt {
  seq: number;
  createdAt: string;
  locked: boolean;
}

export interface MessageQuery {
  afterSeq: number;
  limit: number;
  includeBurned: boolean;
  descending: boolean;
  deviceId?: string;
  senderDeviceId?: string;
  ids?: string[];
}

export interface PairingCode {
  code: string;
  expiresAt: string;
}

export type ServerEvent =
  | { type: "connected"; deviceId: string; latestSeq: number; devices: Device[] }
  | { type: "message:new"; message: Message }
  | ({ type: "message:status" } & Receipt)
  | { type: "message:deleted"; id: string }
  | { type: "devices:updated"; devices: Device[] }
  | { type: "pong"; ts: number };
