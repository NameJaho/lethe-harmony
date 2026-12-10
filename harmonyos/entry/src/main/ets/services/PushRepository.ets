import { common, Want } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AppSettings, BindingInput, ConnectionState, errorText, HealthResponse, InboxMessage, InboxState,
  MessagePayload, MessageReceipt, RevealedMessage, SocketEvent,
} from '../model/PushModels';
import { BackgroundKeepAliveService } from './BackgroundKeepAliveService';
import { ApiError, HttpService, normalizeServerURL } from './HttpService';
import { NotificationService } from './NotificationService';
import { PreferencesService } from './PreferencesService';
import { PushKitService } from './PushKitService';
import { WebSocketService } from './WebSocketService';

const LOG_DOMAIN: number = 0x0100;
const LOG_TAG: string = 'LethePush';
const PAGE_SIZE: number = 50;
const MESSAGE_ID: RegExp = new RegExp('^[A-Za-z0-9._-]{1,128}$');
const PAIRING_CODE: RegExp = new RegExp('^[0-9]{6}$');
const HTTP_LINK: RegExp = new RegExp('^https?://\\S+$', 'i');
const WHITESPACE: RegExp = new RegExp('\\s');
type StateListener = (state: InboxState) => void;

export class PushRepository {
  private settings: AppSettings = new AppSettings();
  private readonly rows: Map<string, InboxMessage> = new Map<string, InboxMessage>();
  private readonly receipts: Map<string, MessageReceipt> = new Map<string, MessageReceipt>();
  private readonly removed: Set<string> = new Set<string>();
  private readonly acknowledging: Set<string> = new Set<string>();
  private readonly listeners: Set<StateListener> = new Set<StateListener>();
  private readonly preferencesService: PreferencesService = new PreferencesService();
  private readonly notificationService: NotificationService = new NotificationService();
  private readonly pushKit: PushKitService = new PushKitService();
  private readonly background: BackgroundKeepAliveService = new BackgroundKeepAliveService();
  private readonly socket: WebSocketService = new WebSocketService(
    (state: ConnectionState): void => {
      this.connection = state;
      this.emit();
    },
    (event: SocketEvent): void => this.onSocketEvent(event),
  );
  private context?: common.UIAbilityContext;
  private client?: HttpService;
  private loading?: Promise<void>;
  private syncing?: Promise<void>;
  private queuedSync: boolean = false;
  private queuedReconcile: boolean = false;
  private foreground: boolean = false;
  private ready: boolean = false;
  private connection: ConnectionState = ConnectionState.Unbound;
  private epoch: number = 0;
  private afterSeq: number = 0;
  private notifyThrough: number = 0;
  private syncError: string = '';
  private highlightId: string = '';
  private highlightVersion: number = 0;
  private pushStatus: string = '绑定后检查';
  private keepAliveStatus: string = '';
  private pushChecking: boolean = false;
  private keepAliveChanging: boolean = false;
  private bindingChanging: boolean = false;
  private pollTimer: number = -1;

  subscribe(listener: StateListener): () => void {
    this.listeners.add(listener);
    listener(this.snapshot());
    return (): void => {
      this.listeners.delete(listener);
    };
  }

  initialize(context: common.UIAbilityContext): Promise<void> {
    this.context = context;
    if (!this.loading) {
      this.loading = this.restore(context);
    }
    return this.loading;
  }

  async resume(context: common.UIAbilityContext): Promise<void> {
    this.foreground = true;
    await this.initialize(context);
    await this.notificationService.check();
    if (!this.foreground || !this.client) {
      this.emit();
      return;
    }
    this.startSocket();
    this.startPolling();
    const current = this.epoch;
    try {
      await this.client.register();
    } catch {
      // HTTP catch-up and WebSocket report their own connection state.
    }
    if (current !== this.epoch || !this.foreground) {
      return;
    }
    this.refreshPushKit();
    this.sync(true);
    if (!this.background.active) {
      this.setKeepAlive(true);
    }
  }

  pause(): void {
    this.foreground = false;
  }

  dispose(): void {
    this.foreground = false;
    this.stopPolling();
    this.socket.stop();
    const context = this.context;
    if (context) {
      this.background.stop(context).catch((): void => {});
    }
    this.context = undefined;
  }

  private startPolling(): void {
    if (this.pollTimer >= 0) {
      return;
    }
    this.pollTimer = setInterval((): void => {
      if (!this.client || this.bindingChanging) {
        return;
      }
      if (this.connection !== ConnectionState.Online) {
        this.sync(false);
      }
    }, 4000);
  }

  private stopPolling(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  focus(id: string): void {
    if (!MESSAGE_ID.test(id)) {
      return;
    }
    this.highlightId = id;
    this.highlightVersion++;
    this.emit();
    if (this.client) {
      this.sync(true);
    }
  }

  async testConnection(input: BindingInput): Promise<HealthResponse> {
    const client = new HttpService(this.candidate(input));
    const health = await client.health();
    if (health.ok !== true) {
      throw new Error('该地址没有返回 Lethe Push 健康状态。');
    }
    if (!input.useCode) {
      await client.testSecret();
    }
    return health;
  }

  async bind(input: BindingInput): Promise<void> {
    if (this.bindingChanging || this.keepAliveChanging) {
      throw new Error('设置正在保存，请稍后重试。');
    }
    this.bindingChanging = true;
    try {
      const next = this.candidate(input);
      if (!next.deviceId) {
        throw new Error('设备尚未初始化，请重新打开应用。');
      }
      const client = new HttpService(next);
      if (input.useCode) {
        const code = input.credential.trim();
        if (!PAIRING_CODE.test(code)) {
          throw new Error('请输入 6 位配对码。');
        }
        const response = await client.claim(code);
        if (typeof response.channelSecret !== 'string' || !response.channelSecret) {
          throw new Error('服务器没有返回 Channel Secret。');
        }
        next.channelSecret = response.channelSecret;
      } else {
        await client.register();
      }
      await this.preferencesService.save(next);
      const changed = next.serverURL !== this.settings.serverURL || next.channelSecret !== this.settings.channelSecret;
      this.socket.stop();
      this.settings = next;
      this.epoch++;
      this.client = new HttpService(next);
      this.syncing = undefined;
      this.acknowledging.clear();
      this.queuedSync = false;
      this.queuedReconcile = false;
      this.pushChecking = false;
      this.pushStatus = '正在检查华为推送';
      this.connection = this.foreground ? ConnectionState.Connecting : ConnectionState.Paused;
      this.syncError = '';
      if (changed) {
        this.rows.clear();
        this.receipts.clear();
        this.removed.clear();
        this.afterSeq = 0;
        this.notifyThrough = 0;
        this.highlightId = '';
        this.storeNotificationCursor(0);
      }
      this.emit();
      await this.requestNotifications();
      this.startSocket();
      this.startPolling();
      this.refreshPushKit();
      this.sync(true);
      if (!this.background.active) {
        this.setKeepAlive(true);
      }
    } finally {
      this.bindingChanging = false;
    }
  }

  async requestNotifications(): Promise<boolean> {
    const context = this.context;
    const enabled = context ? await this.notificationService.request(context) : false;
    this.emit();
    return enabled;
  }

  async refreshPushKit(): Promise<void> {
    const client = this.client;
    if (!client || this.pushChecking) {
      return;
    }
    this.pushChecking = true;
    this.pushStatus = '正在检查华为推送';
    this.emit();
    const current = this.epoch;
    const status = await this.pushKit.register(client);
    if (current === this.epoch) {
      this.pushChecking = false;
      this.pushStatus = status;
      this.emit();
    }
  }

  async setKeepAlive(enabled: boolean): Promise<void> {
    const context = this.context;
    if (!context || !this.client || this.keepAliveChanging || this.bindingChanging) {
      return;
    }
    this.keepAliveChanging = true;
    this.keepAliveStatus = '';
    try {
      if (enabled) {
        await this.background.start(context);
      } else {
        await this.background.stop(context);
        if (!this.foreground) {
          this.pause();
        }
      }
      if (enabled !== this.settings.keepAlive) {
        const next = new AppSettings(this.settings.serverURL, this.settings.channelSecret,
          this.settings.deviceId, this.settings.deviceName, enabled);
        try {
          await this.preferencesService.save(next);
          this.settings = next;
        } catch (reason) {
          if (enabled) {
            await this.background.stop(context);
          }
          throw reason as Error;
        }
      }
    } catch (reason) {
      this.keepAliveStatus = '后台任务未能更新。' + errorText(reason as Error, '请在应用前台重试。');
    } finally {
      this.keepAliveChanging = false;
      this.emit();
    }
  }

  async sync(reconcile: boolean = false): Promise<void> {
    const client = this.client;
    if (!client) {
      return;
    }
    if (reconcile) {
      this.queuedReconcile = true;
    }
    this.queuedSync = true;
    if (!this.syncing) {
      const current = this.epoch;
      this.syncing = this.runSync(client, current);
      this.emit();
    }
    await this.syncing;
  }

  async unlock(message: InboxMessage): Promise<RevealedMessage> {
    const client = this.requireClient();
    const current = this.epoch;
    try {
      const payload = await client.read(message.id);
      if (current !== this.epoch) {
        throw new Error('服务器设置已更改。');
      }
      this.ingest(payload, false, false);
      this.emit();
      return new RevealedMessage(payload);
    } catch (reason) {
      if (current === this.epoch && reason instanceof ApiError && (reason.status === 404 || reason.status === 410)) {
        await this.sync(true);
      }
      throw reason as Error;
    }
  }

  async markRead(message: InboxMessage): Promise<void> {
    if (message.burnAfterRead || message.readAt !== null) {
      return;
    }
    const current = this.epoch;
    const read = await this.requireClient().read(message.id);
    if (current === this.epoch) {
      this.ingest(read, false, false);
      this.emit();
    }
  }

  async delete(message: InboxMessage): Promise<void> {
    const current = this.epoch;
    try {
      await this.requireClient().delete(message.id);
    } catch (reason) {
      if (!(reason instanceof ApiError) || reason.status !== 404) {
        throw reason as Error;
      }
    }
    if (current === this.epoch) {
      this.remove(message.id);
      this.emit();
    }
  }

  async sendMessage(content: string): Promise<void> {
    const trimmed = content.trim();
    if (trimmed.length === 0) {
      throw new Error('请输入要发送的内容。');
    }
    await this.requireClient().sendMessage(content);
  }

  async copy(content: string): Promise<void> {
    try {
      await pasteboard.getSystemPasteboard().setData(pasteboard.createPlainTextData(content));
    } catch (reason) {
      throw new Error(errorText(reason as Error, '写入剪贴板失败。'));
    }
  }

  async openLink(address: string): Promise<void> {
    const context = this.context;
    if (!HTTP_LINK.test(address)) {
      throw new Error('只能打开 HTTP 或 HTTPS 链接。');
    }
    if (!context) {
      throw new Error('当前无法打开链接。');
    }
    try {
      const target: Want = { action: 'ohos.want.action.viewData', entities: ['entity.system.browsable'], uri: address };
      await context.startAbility(target);
    } catch (reason) {
      throw new Error(errorText(reason as Error, '系统无法打开此链接。'));
    }
  }

  private async restore(context: common.UIAbilityContext): Promise<void> {
    try {
      this.settings = await this.preferencesService.open(context);
      this.notifyThrough = await this.preferencesService.readNotificationCursor();
      if (this.settings.isBound()) {
        this.client = new HttpService(this.settings);
        this.connection = ConnectionState.Connecting;
      }
    } catch (reason) {
      this.syncError = errorText(reason as Error, '读不到本机配对设置。');
    } finally {
      this.ready = true;
      this.emit();
    }
  }

  private requireClient(): HttpService {
    if (!this.client) {
      throw new Error('请先绑定服务器。');
    }
    return this.client;
  }

  private candidate(input: BindingInput): AppSettings {
    const address = normalizeServerURL(input.serverURL);
    const name = input.deviceName.trim();
    if (name.length === 0 || name.length > 128) {
      throw new Error('设备名称需要包含 1–128 个字符。');
    }
    const secret = input.useCode ? '' : input.credential.trim();
    if (!input.useCode && (secret.length === 0 || WHITESPACE.test(secret))) {
      throw new Error('请输入有效的 Channel Secret。');
    }
    return new AppSettings(address, secret, this.settings.deviceId, name, this.settings.keepAlive);
  }

  private startSocket(): void {
    if (this.settings.isBound() && !this.socket.running) {
      this.socket.start(this.settings);
    }
  }

  private async runSync(client: HttpService, current: number): Promise<void> {
    try {
      while (this.queuedSync && current === this.epoch) {
        this.queuedSync = false;
        if (this.queuedReconcile) {
          this.queuedReconcile = false;
          await this.reconcile(client, current);
        }
        await this.pullPages(client, current);
        if (current === this.epoch) {
          this.syncError = '';
        }
      }
    } catch (reason) {
      if (current === this.epoch) {
        this.syncError = errorText(reason as Error, '消息同步失败。');
      }
    } finally {
      if (current === this.epoch) {
        this.syncing = undefined;
        this.emit();
      }
    }
  }

  private async reconcile(client: HttpService, current: number): Promise<void> {
    const ids = Array.from(this.rows.keys());
    for (let start = 0; start < ids.length && current === this.epoch; start += PAGE_SIZE) {
      const page = ids.slice(start, start + PAGE_SIZE);
      const payloads = await client.messages(0, page);
      if (current !== this.epoch) {
        return;
      }
      const found = new Set<string>();
      for (const row of payloads) {
        found.add(row.id);
        this.ingest(row, true, false);
      }
      for (const id of page) {
        if (!found.has(id)) {
          this.remove(id);
        }
      }
    }
  }

  private async pullPages(client: HttpService, current: number): Promise<void> {
    let count = PAGE_SIZE;
    while (count === PAGE_SIZE && current === this.epoch) {
      const payloads = await client.messages(this.afterSeq);
      if (current !== this.epoch) {
        return;
      }
      count = payloads.length;
      for (const row of payloads) {
        if (typeof row.seq !== 'number' || row.seq <= this.afterSeq) {
          throw new Error('服务器返回了无效的消息序号。');
        }
        this.ingest(row, true, true);
        this.afterSeq = row.seq;
      }
      if (this.afterSeq > this.notifyThrough) {
        this.notifyThrough = this.afterSeq;
        this.storeNotificationCursor(this.notifyThrough);
      }
      this.emit();
    }
  }

  private onSocketEvent(event: SocketEvent): void {
    switch (event.type) {
      case 'connected':
        this.sync(true);
        break;
      case 'message:new':
        if (event.message) {
          this.ingest(event.message, true, true);
          this.emit();
        }
        break;
      case 'message:status':
        if (event.id && !this.removed.has(event.id)) {
          this.applyReceipt(new MessageReceipt(event.id, event.deliveredAt ?? null, event.readAt ?? null,
            event.burnedAt ?? null));
        }
        break;
      case 'message:deleted':
        if (event.id) {
          this.remove(event.id);
          this.emit();
        }
        break;
      default:
        break;
    }
  }

  private ingest(payload: MessagePayload, acknowledge: boolean, notify: boolean): void {
    if (typeof payload.id !== 'string' || this.removed.has(payload.id)) {
      return;
    }
    const previous = this.rows.get(payload.id);
    const receipt = this.receipts.get(payload.id);
    const knownReceipt = receipt ?? (previous ? new MessageReceipt(previous.id, previous.deliveredAt,
      previous.readAt, previous.burnedAt) : undefined);
    const message = new InboxMessage(payload, knownReceipt);
    if (message.isExpired()) {
      return;
    }
    this.rows.set(message.id, message);
    if (acknowledge && message.deliveredAt === null) {
      this.acknowledge(message.id);
    }
    const context = this.context;
    if (notify && context && !previous && message.seq > this.notifyThrough) {
      this.notificationService.publish(context, message);
    }
  }

  private async acknowledge(id: string): Promise<void> {
    const client = this.client;
    if (!client || this.acknowledging.has(id)) {
      return;
    }
    this.acknowledging.add(id);
    const current = this.epoch;
    try {
      if (!await this.socket.sendAck(id) && current === this.epoch) {
        const receipt = await client.acknowledge(id);
        if (current === this.epoch && !this.removed.has(id)) {
          this.applyReceipt(receipt);
        }
      }
    } catch {
      // A subsequent sync can acknowledge the same message safely.
    } finally {
      if (current === this.epoch) {
        this.acknowledging.delete(id);
      }
    }
  }

  private applyReceipt(receipt: MessageReceipt): void {
    const previous = this.receipts.get(receipt.id);
    const merged = new MessageReceipt(receipt.id, previous?.deliveredAt ?? receipt.deliveredAt,
      previous?.readAt ?? receipt.readAt, previous?.burnedAt ?? receipt.burnedAt);
    this.receipts.set(receipt.id, merged);
    const row = this.rows.get(receipt.id);
    if (row) {
      const updated = new InboxMessage(row, merged);
      this.rows.set(receipt.id, updated);
      if (row.readAt !== updated.readAt || row.burnedAt !== updated.burnedAt) {
        this.emit();
      }
    }
  }

  private remove(id: string): void {
    this.removed.add(id);
    this.rows.delete(id);
    this.receipts.delete(id);
  }

  private storeNotificationCursor(position: number): void {
    this.preferencesService.saveNotificationCursor(position).catch((): void => {
      hilog.warn(LOG_DOMAIN, LOG_TAG, 'Could not save notification cursor');
    });
  }

  private snapshot(): InboxState {
    const state = new InboxState();
    state.settings = this.settings;
    state.ready = this.ready;
    state.connection = this.connection;
    state.syncing = this.syncing !== undefined;
    state.syncError = this.syncError;
    state.messages = Array.from(this.rows.values()).filter((row: InboxMessage): boolean => !row.isExpired())
      .sort((first: InboxMessage, second: InboxMessage): number => second.seq - first.seq);
    state.pushStatus = this.pushStatus;
    state.notificationsEnabled = this.notificationService.enabled;
    state.keepAliveActive = this.background.active;
    state.keepAliveStatus = this.keepAliveStatus;
    state.highlightId = this.highlightId;
    state.highlightVersion = this.highlightVersion;
    return state;
  }

  private emit(): void {
    const state = this.snapshot();
    this.listeners.forEach((listener: StateListener): void => listener(state));
  }
}

export const pushRepository: PushRepository = new PushRepository();
