import { BusinessError } from '@kit.BasicServicesKit';
import { webSocket } from '@kit.NetworkKit';
import { AppSettings, ConnectionState, SocketAck, SocketEvent, SocketPing } from '../model/PushModels';

export class WebSocketService {
  private channel?: webSocket.WebSocket;
  private settings?: AppSettings;
  private retryTimer: number = -1;
  private heartbeat: number = -1;
  private handshakeTimer: number = -1;
  private delay: number = 1000;
  private lastReply: number = 0;
  private online: boolean = false;
  private readonly stateChanged: (state: ConnectionState) => void;
  private readonly received: (event: SocketEvent) => void;

  constructor(stateChanged: (state: ConnectionState) => void, received: (event: SocketEvent) => void) {
    this.stateChanged = stateChanged;
    this.received = received;
  }

  get running(): boolean {
    return this.settings !== undefined;
  }

  start(settings: AppSettings): void {
    this.stop();
    this.settings = settings;
    this.delay = 1000;
    this.stateChanged(ConnectionState.Connecting);
    this.connect();
  }

  stop(): void {
    this.settings = undefined;
    if (this.retryTimer >= 0) {
      clearTimeout(this.retryTimer);
      this.retryTimer = -1;
    }
    this.closeChannel();
  }

  async sendAck(id: string): Promise<boolean> {
    const channel = this.channel;
    if (!channel || !this.online) {
      return false;
    }
    try {
      return await channel.send(JSON.stringify(new SocketAck(id)));
    } catch {
      this.reconnect(channel);
      return false;
    }
  }

  private connect(): void {
    const settings = this.settings;
    if (!settings) {
      return;
    }
    const origin = settings.serverURL.startsWith('https:') ? 'wss:' + settings.serverURL.slice(6) :
      'ws:' + settings.serverURL.slice(5);
    const target = origin + '/ws?platform=harmonyos&deviceId=' + encodeURIComponent(settings.deviceId) +
      '&name=' + encodeURIComponent(settings.deviceName) + '&token=' + encodeURIComponent(settings.channelSecret);
    const channel: webSocket.WebSocket = webSocket.createWebSocket();
    this.channel = channel;
    channel.on('message', (error: BusinessError, data: string | ArrayBuffer): void => {
      if (this.channel !== channel || error || typeof data !== 'string') {
        return;
      }
      this.onMessage(channel, data);
    });
    channel.on('close', (): void => this.reconnect(channel));
    channel.on('error', (): void => this.reconnect(channel));
    this.handshakeTimer = setTimeout((): void => this.reconnect(channel), 12000);
    channel.connect(target).then((ok: boolean): void => {
      if (!ok) {
        this.reconnect(channel);
      }
    }).catch((): void => this.reconnect(channel));
  }

  private onMessage(channel: webSocket.WebSocket, data: string): void {
    try {
      const event: SocketEvent = JSON.parse(data) as SocketEvent;
      if (typeof event.type !== 'string') {
        return;
      }
      this.lastReply = Date.now();
      if (event.type === 'connected' && !this.online) {
        this.online = true;
        this.delay = 1000;
        if (this.handshakeTimer >= 0) {
          clearTimeout(this.handshakeTimer);
          this.handshakeTimer = -1;
        }
        this.stateChanged(ConnectionState.Online);
        this.heartbeat = setInterval((): void => this.ping(channel), 15000);
      }
      this.received(event);
    } catch {
      // Invalid frames are ignored. HTTP catch-up remains available.
    }
  }

  private ping(channel: webSocket.WebSocket): void {
    if (this.channel !== channel) {
      return;
    }
    if (Date.now() - this.lastReply > 40000) {
      this.reconnect(channel);
      return;
    }
    channel.send(JSON.stringify(new SocketPing())).then((sent: boolean): void => {
      if (!sent) {
        this.reconnect(channel);
      }
    }).catch((): void => this.reconnect(channel));
  }

  private reconnect(channel: webSocket.WebSocket): void {
    if (this.channel !== channel || !this.settings) {
      return;
    }
    this.closeChannel();
    this.stateChanged(ConnectionState.Reconnecting);
    this.retryTimer = setTimeout((): void => {
      this.retryTimer = -1;
      this.connect();
    }, this.delay);
    this.delay = Math.min(this.delay * 2, 30000);
  }

  private closeChannel(): void {
    if (this.handshakeTimer >= 0) {
      clearTimeout(this.handshakeTimer);
      this.handshakeTimer = -1;
    }
    if (this.heartbeat >= 0) {
      clearInterval(this.heartbeat);
      this.heartbeat = -1;
    }
    this.online = false;
    const channel = this.channel;
    this.channel = undefined;
    if (channel) {
      channel.off('message');
      channel.off('close');
      channel.off('error');
      channel.close().catch((): void => {});
    }
  }
}
