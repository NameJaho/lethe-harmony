import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { preferences } from '@kit.ArkData';
import { AppSettings, errorText } from '../model/PushModels';

// Store the small binding record and notification cursor. The inbox lives in memory.
export class PreferencesService {
  private store?: preferences.Preferences;

  async open(context: common.UIAbilityContext): Promise<AppSettings> {
    try {
      const options: preferences.Options = { name: 'lethe_push' };
      this.store = await preferences.getPreferences(context, options);
      const stored = await this.store.get('binding', '');
      if (typeof stored === 'string' && stored.length > 0) {
        try {
          const data: AppSettings = JSON.parse(stored) as AppSettings;
          if (typeof data.deviceId === 'string' && data.deviceId.length > 0) {
            return new AppSettings(data.serverURL, data.channelSecret, data.deviceId, data.deviceName, data.keepAlive);
          }
        } catch {
          // Recover from a corrupt local binding.
        }
      }
      const settings = new AppSettings('', '', 'hos-' + util.generateRandomUUID());
      await this.save(settings);
      return settings;
    } catch (reason) {
      throw new Error(errorText(reason as Error, '无法读取手机配对设置。'));
    }
  }

  async save(settings: AppSettings): Promise<void> {
    if (!this.store) {
      throw new Error('本地设置尚未就绪。');
    }
    try {
      await this.store.put('binding', JSON.stringify(settings));
      await this.store.flush();
    } catch (reason) {
      throw new Error(errorText(reason as Error, '无法保存手机配对设置。'));
    }
  }

  async readNotificationCursor(): Promise<number> {
    if (!this.store) {
      return 0;
    }
    try {
      const stored = await this.store.get('notifyThrough', 0);
      return typeof stored === 'number' ? stored : 0;
    } catch {
      return 0;
    }
  }

  async saveNotificationCursor(position: number): Promise<void> {
    if (this.store) {
      try {
        await this.store.put('notifyThrough', position);
        await this.store.flush();
      } catch (reason) {
        throw new Error(errorText(reason as Error, '无法保存通知水位。'));
      }
    }
  }
}
