import { url } from '@kit.ArkTS';
import { http } from '@kit.NetworkKit';
import {
  ApiErrorResponse, AppSettings, DeviceListResponse, DeviceRegistration, errorText, HealthResponse, MessageListResponse,
  MessagePayload, MessageReceipt, MessageResponse, NewMessageRequest, PairingClaim, PairingResponse,
  PushTokenRegistration,
} from '../model/PushModels';

export class ApiError extends Error {
  readonly status: number;

  constructor(status: number, message: string) {
    super(message);
    this.status = status;
  }
}

export function normalizeServerURL(input: string): string {
  try {
    const parsed: url.URL = url.URL.parseURL(input.trim());
    if ((parsed.protocol === 'http:' || parsed.protocol === 'https:') && parsed.hostname.length > 0 &&
      !parsed.username && !parsed.password && !parsed.search && !parsed.hash) {
      return parsed.toString().replace(new RegExp('/+$'), '');
    }
  } catch {
    // Report a single validation error for all malformed URLs.
  }
  throw new Error('请输入有效的 HTTP 或 HTTPS 服务器地址。');
}

export class HttpService {
  private readonly settings: AppSettings;

  constructor(settings: AppSettings) {
    this.settings = settings;
  }

  async health(): Promise<HealthResponse> {
    const text = await this.send('/api/health', http.RequestMethod.GET, '', false);
    return JSON.parse(text) as HealthResponse;
  }

  async testSecret(): Promise<void> {
    const text = await this.send('/api/devices', http.RequestMethod.GET);
    const result: DeviceListResponse = JSON.parse(text) as DeviceListResponse;
    if (!Array.isArray(result.devices)) {
      throw new Error('服务器返回了无法识别的设备列表。');
    }
  }

  async register(): Promise<void> {
    const registration = new DeviceRegistration(this.settings.deviceId, this.settings.deviceName);
    await this.send('/api/devices/register', http.RequestMethod.POST, JSON.stringify(registration));
  }

  async claim(code: string): Promise<PairingResponse> {
    const claim = new PairingClaim(this.settings.deviceId, this.settings.deviceName, code);
    const text = await this.send('/api/pairing/claim', http.RequestMethod.POST, JSON.stringify(claim), false);
    return JSON.parse(text) as PairingResponse;
  }

  async uploadToken(token: string): Promise<void> {
    const registration = new PushTokenRegistration(this.settings.deviceId, token);
    await this.send('/api/devices/push-token', http.RequestMethod.POST, JSON.stringify(registration));
  }

  async messages(afterSeq: number, ids?: string[]): Promise<MessagePayload[]> {
    let query = '?deviceId=' + encodeURIComponent(this.settings.deviceId) + '&afterSeq=' + afterSeq.toString() +
      '&limit=50&includeBurned=true';
    if (ids && ids.length > 0) {
      query += '&ids=' + encodeURIComponent(ids.join(','));
    }
    const text = await this.send('/api/messages' + query, http.RequestMethod.GET);
    const result: MessageListResponse = JSON.parse(text) as MessageListResponse;
    if (!Array.isArray(result.messages)) {
      throw new Error('服务器返回了无法识别的消息列表。');
    }
    return result.messages;
  }

  async acknowledge(id: string): Promise<MessageReceipt> {
    const text = await this.send('/api/messages/' + encodeURIComponent(id) + '/ack', http.RequestMethod.POST);
    return JSON.parse(text) as MessageReceipt;
  }

  async read(id: string): Promise<MessagePayload> {
    const text = await this.send('/api/messages/' + encodeURIComponent(id) + '/read', http.RequestMethod.POST);
    const response: MessageResponse = JSON.parse(text) as MessageResponse;
    return response.message;
  }

  async delete(id: string): Promise<void> {
    await this.send('/api/messages/' + encodeURIComponent(id), http.RequestMethod.DELETE);
  }

  async sendMessage(content: string): Promise<MessagePayload> {
    const payload = new NewMessageRequest(content, this.settings.deviceId, this.settings.deviceName);
    const text = await this.send('/api/messages', http.RequestMethod.POST, JSON.stringify(payload));
    const response: MessageResponse = JSON.parse(text) as MessageResponse;
    return response.message;
  }

  private async send(path: string, method: http.RequestMethod, body: string = '',
    authenticated: boolean = true): Promise<string> {
    const client: http.HttpRequest = http.createHttp();
    const headers: Record<string, string> = {};
    headers['Accept'] = 'application/json';
    if (authenticated) {
      headers['Authorization'] = 'Bearer ' + this.settings.channelSecret;
    }
    const options: http.HttpRequestOptions = {
      method: method,
      header: headers,
      connectTimeout: 8000,
      readTimeout: 12000,
      expectDataType: http.HttpDataType.STRING,
      usingCache: false,
    };
    if (body.length > 0) {
      headers['Content-Type'] = 'application/json';
      options.extraData = body;
    }
    try {
      const response: http.HttpResponse = await client.request(this.settings.serverURL + path, options);
      const text: string = typeof response.result === 'string' ? response.result : '';
      if (response.responseCode < 200 || response.responseCode >= 300) {
        throw new ApiError(response.responseCode, this.errorMessage(response.responseCode, text));
      }
      return text;
    } catch (reason) {
      if (reason instanceof ApiError) {
        throw reason;
      }
      throw new Error(errorText(reason as Error, '无法连接服务器。'));
    } finally {
      client.destroy();
    }
  }

  private errorMessage(status: number, text: string): string {
    try {
      const payload: ApiErrorResponse = JSON.parse(text) as ApiErrorResponse;
      if (typeof payload.error === 'string') {
        return payload.error;
      }
    } catch {
      // A proxy may respond with HTML.
    }
    return '服务器返回 HTTP ' + status.toString() + '。';
  }
}
