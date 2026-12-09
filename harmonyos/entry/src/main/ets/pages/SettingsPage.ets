import { BindingInput, errorText, InboxState } from '../model/PushModels';
import { pushRepository } from '../services/PushRepository';

@Component
export struct SettingsPage {
  @Prop snapshot: InboxState = new InboxState();
  onFinished: () => void = (): void => {};
  @State private address: string = '';
  @State private name: string = '';
  @State private code: string = '';
  @State private secret: string = '';
  @State private useCode: boolean = true;
  @State private saving: boolean = false;
  @State private testing: boolean = false;
  @State private keepAliveUpdating: boolean = false;
  @State private notice: string = '';
  @State private noticeError: boolean = false;
  @State private notificationNotice: string = '';

  aboutToAppear(): void {
    const settings = this.snapshot.settings;
    this.address = settings.serverURL;
    this.name = settings.deviceName;
    this.useCode = !settings.isBound();
    this.secret = settings.channelSecret;
  }

  build() {
    Scroll() {
      Column({ space: 14 }) {
        this.bindingCard()
        if (this.snapshot.settings.isBound()) {
          this.notificationsCard()
          this.backgroundCard()
        }
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 22 })
    }
    .scrollBar(BarState.Auto)
    .width('100%')
    .layoutWeight(1)
  }

  @Builder
  private bindingCard() {
    Column({ space: 9 }) {
      Text(this.snapshot.settings.isBound() ? '服务器连接' : '绑定手机')
        .fontSize(21).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
      Text('服务器地址')
        .fontSize(13).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
      TextInput({ text: this.address, placeholder: 'http://192.168.1.10:8787' })
        .type(InputType.URL)
        .onChange((value: string): void => { this.address = value; })
        .accessibilityText('服务器地址')
      Text('设备名称')
        .fontSize(13).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
      TextInput({ text: this.name, placeholder: '鸿蒙手机' })
        .maxLength(128)
        .onChange((value: string): void => { this.name = value; })
        .accessibilityText('设备名称')
      Row({ space: 8 }) {
        Button('6 位配对码')
          .layoutWeight(1)
          .backgroundColor(this.useCode ? $r('app.color.pine') : $r('app.color.pine_soft'))
          .fontColor(this.useCode ? Color.White : $r('app.color.accent'))
          .onClick((): void => { this.useCode = true; this.notice = ''; })
        Button('Channel Secret')
          .layoutWeight(1)
          .backgroundColor(this.useCode ? $r('app.color.pine_soft') : $r('app.color.pine'))
          .fontColor(this.useCode ? $r('app.color.accent') : Color.White)
          .onClick((): void => { this.useCode = false; this.notice = ''; })
      }
      .width('100%').margin({ top: 4 })
      if (this.useCode) {
        Text('在 Mac 菜单栏或 Web 控制台生成配对码。')
          .fontSize(13).fontColor($r('app.color.muted'))
        TextInput({ text: this.code, placeholder: '输入 6 位配对码' })
          .type(InputType.Number)
          .maxLength(6)
          .onChange((value: string): void => { this.code = value; })
          .accessibilityText('6 位配对码')
      } else {
        TextInput({ text: this.secret, placeholder: '输入 Channel Secret' })
          .type(InputType.Password)
          .onChange((value: string): void => { this.secret = value; })
          .accessibilityText('Channel Secret')
      }
      Row({ space: 8 }) {
        Button(this.testing ? '测试中…' : '测试连接')
          .backgroundColor($r('app.color.pine_soft')).fontColor($r('app.color.accent'))
          .enabled(!this.testing && !this.saving)
          .onClick((): void => { this.test(); })
        Button(this.saving ? '绑定中…' : (this.useCode ? '配对码一键绑定' : '保存并连接'))
          .backgroundColor($r('app.color.pine')).fontColor(Color.White)
          .enabled(!this.saving && !this.testing)
          .onClick((): void => { this.save(); })
      }
      .width('100%').margin({ top: 4 })
      if (this.notice.length > 0) {
        Text(this.notice).fontSize(13)
          .fontColor(this.noticeError ? $r('app.color.danger') : $r('app.color.accent'))
      }
      if (!this.snapshot.settings.isBound() && this.snapshot.syncError.length > 0) {
        Text(this.snapshot.syncError).fontSize(13).fontColor($r('app.color.danger'))
      }
    }
    .padding(16).width('100%').alignItems(HorizontalAlign.Start)
    .backgroundColor($r('app.color.panel')).borderRadius(16)
    .border({ width: 1, color: $r('app.color.border') })
  }

  @Builder
  private notificationsCard() {
    Column({ space: 8 }) {
      Text('通知').fontSize(17).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
      Row({ space: 8 }) {
        Text(this.snapshot.notificationsEnabled ? '系统通知已允许' : '系统通知未允许')
          .layoutWeight(1).fontSize(13).fontColor($r('app.color.muted'))
        Button('请求权限').fontSize(12).height(32)
          .backgroundColor($r('app.color.pine_soft')).fontColor($r('app.color.accent'))
          .onClick((): void => { this.requestPermission(); })
      }
      .width('100%')
      if (this.notificationNotice.length > 0) {
        Text(this.notificationNotice).fontSize(13).fontColor($r('app.color.muted'))
      }
      Text('华为 Push Kit').fontSize(14).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
      Text(this.snapshot.pushStatus).fontSize(13).fontColor($r('app.color.muted'))
      Button('重新检查 Push Token').fontSize(12).height(32)
        .backgroundColor($r('app.color.pine_soft')).fontColor($r('app.color.accent'))
        .onClick((): void => { pushRepository.refreshPushKit(); })
    }
    .padding(16).width('100%').alignItems(HorizontalAlign.Start)
    .backgroundColor($r('app.color.panel')).borderRadius(16)
    .border({ width: 1, color: $r('app.color.border') })
  }

  @Builder
  private backgroundCard() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text('后台保活').layoutWeight(1).fontSize(17).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        Toggle({ type: ToggleType.Switch, isOn: this.snapshot.keepAliveActive })
          .selectedColor($r('app.color.pine'))
          .enabled(!this.keepAliveUpdating)
          .accessibilityText('后台保活')
          .onChange((enabled: boolean): void => { this.updateKeepAlive(enabled); })
      }
      .width('100%')
      Text('申请数据传输长时任务，尽量在切后台后保持连接。系统可停止任务，回到前台会补同步。')
        .fontSize(13).fontColor($r('app.color.muted'))
      if (this.snapshot.keepAliveStatus.length > 0) {
        Text(this.snapshot.keepAliveStatus).fontSize(13).fontColor($r('app.color.danger'))
      }
    }
    .padding(16).width('100%').alignItems(HorizontalAlign.Start)
    .backgroundColor($r('app.color.panel')).borderRadius(16)
    .border({ width: 1, color: $r('app.color.border') })
  }

  private input(): BindingInput {
    return new BindingInput(this.address, this.name, this.useCode, this.useCode ? this.code : this.secret);
  }

  private async test(): Promise<void> {
    this.testing = true;
    this.notice = '';
    try {
      const health = await pushRepository.testConnection(this.input());
      this.noticeError = false;
      this.notice = '连接成功 · ' + health.onlineDevices.toString() +
        (this.useCode ? ' 台设备在线，绑定时验证配对码。' : ' 台设备在线，密钥已通过验证。');
    } catch (reason) {
      this.noticeError = true;
      this.notice = errorText(reason as Error, '连接测试失败。');
    } finally {
      this.testing = false;
    }
  }

  private async save(): Promise<void> {
    this.saving = true;
    this.notice = '';
    try {
      await pushRepository.bind(this.input());
      this.code = '';
      this.onFinished();
    } catch (reason) {
      this.noticeError = true;
      this.notice = errorText(reason as Error, '无法绑定服务器。');
    } finally {
      this.saving = false;
    }
  }

  private async requestPermission(): Promise<void> {
    const enabled = await pushRepository.requestNotifications();
    this.notificationNotice = enabled ? '' : '可在手机系统设置中允许 Lethe Push 通知。';
  }

  private async updateKeepAlive(enabled: boolean): Promise<void> {
    this.keepAliveUpdating = true;
    try {
      await pushRepository.setKeepAlive(enabled);
    } finally {
      this.keepAliveUpdating = false;
    }
  }
}
