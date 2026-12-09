import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { pushRepository } from '../services/PushRepository';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    pushRepository.initialize(this.context);
    this.focusFromWant(want);
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    this.focusFromWant(want);
  }

  onWindowStageCreate(stage: window.WindowStage): void {
    stage.loadContent('pages/Index').catch((error: BusinessError): void => {
      hilog.error(0x0100, 'LethePush', 'Could not load inbox, error %{public}d', error.code);
    });
  }

  onForeground(): void {
    pushRepository.resume(this.context);
  }

  onBackground(): void {
    pushRepository.pause();
  }

  onDestroy(): void {
    pushRepository.dispose();
  }

  private focusFromWant(want: Want): void {
    const messageId = want.parameters?.['messageId'];
    if (typeof messageId === 'string') {
      pushRepository.focus(messageId);
    }
  }
}
