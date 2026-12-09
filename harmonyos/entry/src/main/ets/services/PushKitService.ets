import { BusinessError } from '@kit.BasicServicesKit';
import { pushService } from '@kit.PushKit';
import { HttpService } from './HttpService';

export class PushKitService {
  async register(api: HttpService): Promise<string> {
    try {
      const health = await api.health();
      if (!health.huaweiPushEnabled) {
        return '服务端尚未启用华为推送';
      }
    } catch {
      return '暂时无法检查服务器的华为推送状态';
    }
    let token: string;
    try {
      token = await pushService.getToken();
      if (token.length === 0) {
        return '未获取 Push Token，请检查 AGC 推送服务和应用签名';
      }
    } catch (reason) {
      const error = reason as BusinessError;
      return '未获取 Push Token，请检查 AGC 推送服务和应用签名' +
        (typeof error?.code === 'number' ? '（' + error.code.toString() + '）' : '');
    }
    try {
      await api.uploadToken(token);
      return '已上报 Push Token';
    } catch {
      return '已获取 Push Token，上报失败，可在此重试';
    }
  }
}
