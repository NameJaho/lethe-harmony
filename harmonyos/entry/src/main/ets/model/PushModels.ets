export class AppSettings {
  serverURL: string;
  channelSecret: string;
  deviceId: string;
  deviceName: string;
  keepAlive: boolean;

  constructor(serverURL: string = '', channelSecret: string = '', deviceId: string = '',
    deviceName: string = '鸿蒙手机', keepAlive: boolean = false) {
    this.serverURL = serverURL;
    this.channelSecret = channelSecret;
    this.deviceId = deviceId;
    this.deviceName = deviceName;
    this.keepAlive = keepAlive;
  }

  isBound(): boolean {
    return this.serverURL.length > 0 && this.channelSecret.length > 0;
  }
}

export class BindingInput {
  serverURL: string;
  deviceName: string;
  useCode: boolean;
  credential: string;

  constructor(serverURL: string, deviceName: string, useCode: boolean, credential: string) {
    this.serverURL = serverURL;
    this.deviceName = deviceName;
    this.useCode = useCode;
    this.credential = credential;
  }
}

export class DeviceRegistration {
  deviceId: string;
  name: string;
  platform: string = 'harmonyos';

  constructor(deviceId: string, name: string) {
    this.deviceId = deviceId;
    this.name = name;
  }
}

export class PairingClaim extends DeviceRegistration {
  code: string;

  constructor(deviceId: string, name: string, code: string) {
    super(deviceId, name);
    this.code = code;
  }
}

export class PushTokenRegistration {
  deviceId: string;
  pushToken: string;
  pushProvider: string = 'huawei';

  constructor(deviceId: string, token: string) {
    this.deviceId = deviceId;
    this.pushToken = token;
  }
}

export class NewMessageRequest {
  content: string;
  senderDeviceId: string;
  senderName: string;
  burnAfterRead: boolean = false;

  constructor(content: string, senderDeviceId: string, senderName: string) {
    this.content = content;
    this.senderDeviceId = senderDeviceId;
    this.senderName = senderName;
  }
}

export interface PushDevice {
  id: string;
  name: string;
  platform: string;
  pushProvider: string | null;
  lastSeenAt: string;
  createdAt: string;
  online: boolean;
}

export interface HealthResponse {
  ok: boolean;
  version: string;
  huaweiPushEnabled: boolean;
  onlineDevices: number;
  lanUrls: string[];
  serverTime: string;
}

export interface PairingResponse {
  channelSecret: string;
  device: PushDevice;
}

export interface DeviceListResponse {
  devices: PushDevice[];
}

export interface ApiErrorResponse {
  error: string;
}

export interface MessagePayload {
  id: string;
  seq: number;
  title: string | null;
  content: string;
  contentType: string;
  senderDeviceId: string | null;
  senderName: string;
  targetDeviceId: string | null;
  burnAfterRead: boolean;
  expiresAt: string | null;
  deliveredAt: string | null;
  readAt: string | null;
  burnedAt: string | null;
  createdAt: string;
  locked: boolean;
}

export interface MessageListResponse {
  messages: MessagePayload[];
}

export interface MessageResponse {
  message: MessagePayload;
}

export class MessageReceipt {
  id: string;
  deliveredAt: string | null;
  readAt: string | null;
  burnedAt: string | null;

  constructor(id: string, deliveredAt: string | null, readAt: string | null, burnedAt: string | null) {
    this.id = id;
    this.deliveredAt = deliveredAt;
    this.readAt = readAt;
    this.burnedAt = burnedAt;
  }
}

export class InboxMessage implements MessagePayload {
  readonly id: string;
  readonly seq: number;
  readonly title: string | null;
  readonly content: string;
  readonly contentType: string;
  readonly senderDeviceId: string | null;
  readonly senderName: string;
  readonly targetDeviceId: string | null;
  readonly burnAfterRead: boolean;
  readonly expiresAt: string | null;
  readonly deliveredAt: string | null;
  readonly readAt: string | null;
  readonly burnedAt: string | null;
  readonly createdAt: string;
  readonly locked: boolean;

  constructor(message: MessagePayload, receipt?: MessageReceipt) {
    this.id = message.id;
    this.seq = message.seq;
    this.title = message.title;
    this.burnAfterRead = message.burnAfterRead;
    this.burnedAt = message.burnedAt ?? receipt?.burnedAt ?? null;
    this.content = this.burnAfterRead ? '' : message.content;
    this.contentType = message.contentType;
    this.senderDeviceId = message.senderDeviceId;
    this.senderName = message.senderName;
    this.targetDeviceId = message.targetDeviceId;
    this.expiresAt = message.expiresAt;
    this.deliveredAt = message.deliveredAt ?? receipt?.deliveredAt ?? null;
    this.readAt = message.readAt ?? receipt?.readAt ?? null;
    this.createdAt = message.createdAt;
    this.locked = this.burnAfterRead && this.burnedAt === null;
  }

  isExpired(): boolean {
    return this.expiresAt !== null && Date.parse(this.expiresAt) <= Date.now();
  }
}

export class RevealedMessage {
  id: string;
  title: string;
  content: string;

  constructor(message: MessagePayload) {
    this.id = message.id;
    this.title = message.title ?? '阅后即焚';
    this.content = message.content;
  }
}

export interface SocketEvent {
  type: string;
  deviceId?: string;
  latestSeq?: number;
  devices?: PushDevice[];
  message?: MessagePayload;
  id?: string;
  deliveredAt?: string | null;
  readAt?: string | null;
  burnedAt?: string | null;
  ts?: number;
}

export class SocketPing {
  type: string = 'ping';
  ts: number = Date.now();
}

export class SocketAck {
  type: string = 'ack';
  messageId: string;

  constructor(messageId: string) {
    this.messageId = messageId;
  }
}

export enum ConnectionState {
  Unbound = '未配对',
  Connecting = '连接中',
  Online = '实时在线',
  Reconnecting = '正在重连',
  Paused = '已暂停',
}

export class InboxState {
  settings: AppSettings = new AppSettings();
  messages: InboxMessage[] = [];
  connection: ConnectionState = ConnectionState.Unbound;
  ready: boolean = false;
  syncing: boolean = false;
  syncError: string = '';
  pushStatus: string = '绑定后检查';
  notificationsEnabled: boolean = false;
  keepAliveActive: boolean = false;
  keepAliveStatus: string = '';
  highlightId: string = '';
  highlightVersion: number = 0;
}

export function firstLink(content: string): string {
  const pattern = new RegExp("https?://[^\\s<>\"'，。！？；、）】]+", 'i');
  const match = content.match(pattern);
  return match ? match[0].replace(new RegExp('[.,!?;:)}]+$'), '') : '';
}

export function timeLabel(value: string): string {
  const date = new Date(value);
  if (isNaN(date.getTime())) {
    return '';
  }
  const dateLabel = (date.getMonth() + 1).toString() + '月' + date.getDate().toString() + '日';
  const time = date.getHours().toString().padStart(2, '0') + ':' + date.getMinutes().toString().padStart(2, '0');
  return dateLabel + ' ' + time;
}

export function errorText(error: Error, fallback: string): string {
  return typeof error?.message === 'string' && error.message.length > 0 ? error.message : fallback;
}
