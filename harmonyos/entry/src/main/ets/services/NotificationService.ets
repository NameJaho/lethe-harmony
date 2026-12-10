import { common, Want, wantAgent } from '@kit.AbilityKit';
import { notificationManager } from '@kit.NotificationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { InboxMessage } from '../model/PushModels';

export function entryWant(context: common.UIAbilityContext, requestCode: number, messageId: string = ''):
  wantAgent.WantAgentInfo {
  const target: Want = {
    bundleName: context.abilityInfo.bundleName,
    abilityName: context.abilityInfo.name,
    action: 'ohos.want.action.home',
  };
  if (messageId.length > 0) {
    const parameters: Record<string, Object> = {};
    parameters['messageId'] = messageId;
    target.parameters = parameters;
  }
  const info: wantAgent.WantAgentInfo = {
    wants: [target],
    actionType: wantAgent.OperationType.START_ABILITY,
    requestCode: requestCode,
    actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
  };
  return info;
}

export class NotificationService {
  enabled: boolean = false;

  async check(): Promise<boolean> {
    try {
      this.enabled = await notificationManager.isNotificationEnabled();
    } catch {
      this.enabled = false;
    }
    return this.enabled;
  }

  async request(context: common.UIAbilityContext): Promise<boolean> {
    try {
      if (!await this.check()) {
        await notificationManager.requestEnableNotification(context);
      }
    } catch {
      // The user can also enable notifications in system settings.
    }
    return this.check();
  }

  async publish(context: common.UIAbilityContext, message: InboxMessage): Promise<void> {
    if (!this.enabled || message.isExpired() || message.burnedAt !== null) {
      return;
    }
    try {
      const id = message.seq % 2147483647;
      const agent = await wantAgent.getWantAgent(entryWant(context, id, message.id));
      const normal: notificationManager.NotificationBasicContent = {
        title: (message.title ?? ('来自 ' + message.senderName)).slice(0, 64),
        text: message.locked ? '收到一条阅后即焚消息，打开后手动解锁。' : message.content.slice(0, 200),
      };
      const content: notificationManager.NotificationContent = {
        notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: normal,
      };
      const request: notificationManager.NotificationRequest = {
        id: id,
        appMessageId: message.id,
        content: content,
        notificationSlotType: notificationManager.SlotType.SOCIAL_COMMUNICATION,
        wantAgent: agent,
      };
      if (message.expiresAt !== null) {
        request.autoDeletedTime = Date.parse(message.expiresAt);
      }
      await notificationManager.publish(request);
    } catch {
      hilog.warn(0x0100, 'LethePush', 'Local notification did not publish');
    }
  }
}
