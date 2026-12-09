import { common, wantAgent } from '@kit.AbilityKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { errorText } from '../model/PushModels';
import { entryWant } from './NotificationService';

export class BackgroundKeepAliveService {
  active: boolean = false;

  async start(context: common.UIAbilityContext): Promise<void> {
    if (this.active) {
      return;
    }
    try {
      const agent = await wantAgent.getWantAgent(entryWant(context, 2147483647));
      // The API 12 UIAbility overload uses the manifest name for DATA_TRANSFER.
      await backgroundTaskManager.startBackgroundRunning(context, ['dataTransfer'], agent);
      this.active = true;
    } catch (reason) {
      throw new Error(errorText(reason as Error, '系统未批准数据传输长时任务。'));
    }
  }

  async stop(context: common.UIAbilityContext): Promise<void> {
    if (!this.active) {
      return;
    }
    try {
      await backgroundTaskManager.stopBackgroundRunning(context);
      this.active = false;
    } catch (reason) {
      throw new Error(errorText(reason as Error, '系统未能停止数据传输长时任务。'));
    }
  }
}
