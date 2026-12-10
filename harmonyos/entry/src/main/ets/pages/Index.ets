import { promptAction } from '@kit.ArkUI';
import { ConnectionState, errorText, firstLink, InboxMessage, InboxState, RevealedMessage, timeLabel }
  from '../model/PushModels';
import { pushRepository } from '../services/PushRepository';
import { SettingsPage } from './SettingsPage';

@Entry
@Component
struct Index {
  @State private snapshot: InboxState = new InboxState();
  @State private settingsVisible: boolean = false;
  @State private refreshing: boolean = false;
  @State private revealed: RevealedMessage | null = null;
  @State private unlockingId: string = '';
  @State private deletingId: string = '';
  @State private draftText: string = '';
  @State private sending: boolean = false;
  @State private bannerMessage: InboxMessage | null = null;
  private readonly scroller: Scroller = new Scroller();
  private unsubscribe?: () => void;
  private focusTimer: number = -1;
  private bannerTimer: number = -1;
  private lastSeenSeq: number = -1;
  private lastFocus: number = -1;
  private visible: boolean = true;

  aboutToAppear(): void {
    this.unsubscribe = pushRepository.subscribe((state: InboxState): void => { this.updateState(state); });
  }

  aboutToDisappear(): void {
    this.unsubscribe?.();
    if (this.focusTimer >= 0) {
      clearTimeout(this.focusTimer);
      this.focusTimer = -1;
    }
    if (this.bannerTimer >= 0) {
      clearTimeout(this.bannerTimer);
      this.bannerTimer = -1;
    }
    this.revealed = null;
  }

  onPageHide(): void {
    this.visible = false;
    this.revealed = null;
  }

  onPageShow(): void {
    this.visible = true;
  }

  onBackPress(): boolean {
    if (this.revealed !== null) {
      this.revealed = null;
      return true;
    }
    if (this.settingsVisible && this.snapshot.settings.isBound()) {
      this.settingsVisible = false;
      return true;
    }
    return false;
  }

  build() {
    Column({ space: 12 }) {
      this.header()
      if (this.bannerMessage !== null) {
        this.incomingBanner(this.bannerMessage)
      }
      if (!this.snapshot.ready) {
        Text('正在载入设置…').fontSize(14).fontColor($r('app.color.muted')).padding(20)
      } else if (!this.snapshot.settings.isBound() || this.settingsVisible) {
        SettingsPage({
          snapshot: this.snapshot,
          onFinished: (): void => { this.settingsVisible = false; this.toast('手机已绑定'); },
        })
      } else if (this.revealed !== null) {
        this.revealCard()
      } else {
        this.inbox()
      }
    }
    .width('100%').height('100%').alignItems(HorizontalAlign.Start)
    .backgroundColor($r('app.color.canvas'))
  }

  @Builder
  private header() {
    Row({ space: 10 }) {
      Image($r('app.media.app_icon')).width(42).height(42).objectFit(ImageFit.Contain)
      Column({ space: 4 }) {
        Text('Lethe Push').fontSize(22).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        Text(this.snapshot.connection)
          .fontSize(12).fontWeight(FontWeight.Medium)
          .fontColor(this.snapshot.connection === ConnectionState.Online ? $r('app.color.accent') : $r('app.color.muted'))
          .backgroundColor(this.snapshot.connection === ConnectionState.Online ? $r('app.color.pine_soft') :
            $r('app.color.panel'))
          .padding({ left: 9, right: 9, top: 3, bottom: 3 }).borderRadius(12)
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1)
      if (this.snapshot.settings.isBound()) {
        Button(this.settingsVisible ? '收件箱' : '设置')
          .backgroundColor($r('app.color.pine_soft')).fontColor($r('app.color.accent'))
          .height(36)
          .onClick((): void => {
            this.revealed = null;
            this.settingsVisible = !this.settingsVisible;
          })
      }
    }
    .width('100%').padding({ left: 16, right: 16, top: 14 })
  }

  @Builder
  private inbox() {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        TextInput({ text: this.draftText, placeholder: '发送文本或链接到电脑…' })
          .layoutWeight(1)
          .height(40)
          .backgroundColor($r('app.color.panel'))
          .fontColor($r('app.color.ink'))
          .placeholderColor($r('app.color.muted'))
          .borderRadius(10)
          .onChange((value: string): void => { this.draftText = value; })
          .onSubmit((): void => { this.sendToComputer(); })
        Button(this.sending ? '发送中' : '发送')
          .height(40)
          .backgroundColor($r('app.color.pine'))
          .fontColor(Color.White)
          .enabled(!this.sending && this.draftText.trim().length > 0)
          .onClick((): void => { this.sendToComputer(); })
      }
      .width('100%').padding({ left: 16, right: 16 })
      Row() {
        Text('收件箱').fontSize(20).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink')).layoutWeight(1)
        if (this.snapshot.syncing) {
          Text('同步中…').fontSize(12).fontColor($r('app.color.muted'))
        }
      }
      .width('100%').padding({ left: 16, right: 16 })
      if (this.snapshot.syncError.length > 0) {
        Text(this.snapshot.syncError + ' 下拉可重试。').fontSize(13).fontColor($r('app.color.danger'))
          .padding({ left: 16, right: 16 })
      }
      Refresh({ refreshing: this.refreshing }) {
        List({ scroller: this.scroller, space: 10 }) {
          if (this.snapshot.messages.length === 0) {
            ListItem() {
              Column({ space: 8 }) {
                Text('还没有消息').fontSize(17).fontWeight(FontWeight.Medium).fontColor($r('app.color.ink'))
                Text('从 Mac 或 Web 控制台发送消息，下拉可同步。').fontSize(13).fontColor($r('app.color.muted'))
              }
              .alignItems(HorizontalAlign.Start).padding(18).width('100%')
              .backgroundColor($r('app.color.panel')).borderRadius(14)
            }
          }
          ForEach(this.snapshot.messages, (message: InboxMessage) => {
            ListItem() { this.messageCard(message) }
          }, (message: InboxMessage): string => message.id + (message.burnedAt ?? '') + (message.readAt ?? ''))
        }
        .width('100%').height('100%')
        .padding({ left: 16, right: 16, top: 4, bottom: 18 })
        .scrollBar(BarState.Auto)
      }
      .layoutWeight(1).width('100%')
      .onRefreshing((): void => { this.refreshInbox(); })
    }
    .alignItems(HorizontalAlign.Start).layoutWeight(1).width('100%')
  }

  @Builder
  private messageCard(message: InboxMessage) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Text(message.senderName).fontSize(12).fontWeight(FontWeight.Medium).fontColor($r('app.color.accent'))
          .padding({ left: 7, right: 7, top: 3, bottom: 3 })
          .backgroundColor($r('app.color.pine_soft')).borderRadius(8)
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: 130 })
        Text(timeLabel(message.createdAt)).fontSize(12).fontColor($r('app.color.muted')).layoutWeight(1)
        if (message.burnAfterRead) {
          Text(message.locked ? '阅后即焚' : '已焚毁').fontSize(12).fontColor($r('app.color.amber'))
            .padding({ left: 7, right: 7, top: 3, bottom: 3 })
            .backgroundColor($r('app.color.amber_soft')).borderRadius(8)
        } else if (message.readAt !== null) {
          Text('已读').fontSize(12).fontColor($r('app.color.muted'))
        }
      }
      .width('100%')
      if (message.title !== null) {
        Text(message.title).fontSize(17).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
      }
      if (message.burnAfterRead) {
        Text(message.locked ? '解锁后只能查看一次。' : '此消息的内容已清除。')
          .fontSize(14).fontColor($r('app.color.amber'))
      } else {
        Text(message.content).fontSize(15).fontColor($r('app.color.ink')).copyOption(CopyOptions.LocalDevice)
      }
      Row({ space: 5 }) {
        if (message.locked) {
          Button(this.unlockingId === message.id ? '解锁中…' : '解锁查看')
            .height(32).fontSize(13).backgroundColor($r('app.color.amber_soft')).fontColor($r('app.color.amber'))
            .enabled(this.unlockingId.length === 0)
            .onClick((): void => { this.unlockMessage(message); })
        }
        if (!message.burnAfterRead) {
          Button('复制').height(32).fontSize(13).backgroundColor($r('app.color.pine_soft')).fontColor($r('app.color.accent'))
            .onClick((): void => { this.copyMessage(message.content, message); })
          if (firstLink(message.content).length > 0) {
            Button('打开链接').height(32).fontSize(13)
              .backgroundColor($r('app.color.pine_soft')).fontColor($r('app.color.accent'))
              .onClick((): void => { this.openLink(firstLink(message.content), message); })
          }
          if (message.readAt === null) {
            Button('标为已读').height(32).fontSize(13)
              .backgroundColor($r('app.color.canvas')).fontColor($r('app.color.muted'))
              .onClick((): void => { this.markRead(message); })
          }
        }
        Blank()
        Button('删除').height(32).fontSize(13).backgroundColor($r('app.color.canvas')).fontColor($r('app.color.danger'))
          .enabled(this.deletingId.length === 0)
          .onClick((): void => { this.deleteMessage(message); })
      }
      .width('100%')
    }
    .width('100%').alignItems(HorizontalAlign.Start).padding(14)
    .backgroundColor($r('app.color.panel')).borderRadius(14)
    .border({ width: this.snapshot.highlightId === message.id ? 2 : 1,
      color: this.snapshot.highlightId === message.id ? $r('app.color.accent') : $r('app.color.border') })
  }

  @Builder
  private revealCard() {
    Column({ space: 12 }) {
      Text(this.revealed?.title ?? '阅后即焚').fontSize(22).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
      Text('内容已从收件箱清除。退出此页后无法再次打开。').fontSize(14).fontColor($r('app.color.amber'))
      Scroll() {
        Text(this.revealed?.content ?? '').width('100%').fontSize(16).fontColor($r('app.color.ink'))
          .copyOption(CopyOptions.LocalDevice)
      }
      .width('100%').layoutWeight(1)
      Row({ space: 8 }) {
        Button('复制内容').backgroundColor($r('app.color.pine_soft')).fontColor($r('app.color.accent'))
          .onClick((): void => { this.copyMessage(this.revealed?.content ?? ''); })
        if (firstLink(this.revealed?.content ?? '').length > 0) {
          Button('打开链接').backgroundColor($r('app.color.pine_soft')).fontColor($r('app.color.accent'))
            .onClick((): void => { this.openLink(firstLink(this.revealed?.content ?? '')); })
        }
        Blank()
        Button('完成').backgroundColor($r('app.color.pine')).fontColor(Color.White)
          .onClick((): void => { this.revealed = null; })
      }
      .width('100%')
    }
    .layoutWeight(1).width('100%').padding(16).alignItems(HorizontalAlign.Start)
    .backgroundColor($r('app.color.panel')).borderRadius(14)
    .border({ width: 1, color: $r('app.color.border') })
  }

  @Builder
  private incomingBanner(message: InboxMessage) {
    Row() {
      Row({ space: 10 }) {
        Column({ space: 3 }) {
          Text('来自 ' + message.senderName)
            .fontSize(12).fontWeight(FontWeight.Medium).fontColor($r('app.color.accent'))
            .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(message.locked ? '收到一条阅后即焚消息，点击解锁查看' : message.content)
            .fontSize(14).fontColor($r('app.color.ink'))
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start).layoutWeight(1)
        if (!message.burnAfterRead) {
          Button('复制')
            .height(32).fontSize(13)
            .backgroundColor($r('app.color.pine')).fontColor(Color.White)
            .onClick((): void => {
              this.dismissBanner();
              this.copyMessage(message.content, message);
            })
        }
        Button('×')
          .height(32).width(32).fontSize(16)
          .backgroundColor($r('app.color.canvas')).fontColor($r('app.color.muted'))
          .onClick((): void => { this.dismissBanner(); })
      }
      .width('100%').padding({ left: 14, right: 12, top: 10, bottom: 10 })
      .backgroundColor($r('app.color.panel')).borderRadius(12)
      .border({ width: 1.5, color: $r('app.color.pine') })
    }
    .width('100%').padding({ left: 16, right: 16 })
  }

  private showBanner(message: InboxMessage): void {
    this.bannerMessage = message;
    if (this.bannerTimer >= 0) {
      clearTimeout(this.bannerTimer);
    }
    this.bannerTimer = setTimeout((): void => {
      this.bannerTimer = -1;
      this.bannerMessage = null;
    }, 8000);
  }

  private dismissBanner(): void {
    if (this.bannerTimer >= 0) {
      clearTimeout(this.bannerTimer);
      this.bannerTimer = -1;
    }
    this.bannerMessage = null;
  }

  private updateState(state: InboxState): void {
    const newest = state.messages.length > 0 ? state.messages[0] : null;
    if (newest !== null) {
      if (this.lastSeenSeq >= 0 && newest.seq > this.lastSeenSeq && this.visible &&
        newest.senderDeviceId !== state.settings.deviceId) {
        this.showBanner(newest);
      }
      if (newest.seq > this.lastSeenSeq) {
        this.lastSeenSeq = newest.seq;
      }
    } else if (state.ready && this.lastSeenSeq < 0) {
      this.lastSeenSeq = 0;
    }
    this.snapshot = state;
    if (!state.highlightId || state.highlightVersion === this.lastFocus) {
      return;
    }
    const position = state.messages.findIndex((message: InboxMessage): boolean => message.id === state.highlightId);
    if (position >= 0) {
      this.lastFocus = state.highlightVersion;
      this.settingsVisible = false;
      this.revealed = null;
      if (this.focusTimer >= 0) {
        clearTimeout(this.focusTimer);
      }
      this.focusTimer = setTimeout((): void => {
        this.focusTimer = -1;
        const index = this.snapshot.messages.findIndex((message: InboxMessage): boolean => message.id === state.highlightId);
        if (index >= 0 && this.visible && !this.settingsVisible && this.revealed === null) {
          this.scroller.scrollToIndex(index, false, ScrollAlign.CENTER);
          this.markRead(this.snapshot.messages[index]);
        }
      }, 100);
    }
  }

  private async refreshInbox(): Promise<void> {
    this.refreshing = true;
    try {
      await pushRepository.sync(true);
    } finally {
      this.refreshing = false;
    }
  }

  private async unlockMessage(message: InboxMessage): Promise<void> {
    if (this.unlockingId.length > 0) {
      return;
    }
    this.unlockingId = message.id;
    try {
      const revealed = await pushRepository.unlock(message);
      if (this.visible && !this.settingsVisible) {
        this.revealed = revealed;
      }
    } catch (reason) {
      this.toast(errorText(reason as Error, '无法解锁消息。'));
    } finally {
      this.unlockingId = '';
    }
  }

  private async markRead(message: InboxMessage): Promise<void> {
    try {
      await pushRepository.markRead(message);
    } catch (reason) {
      this.toast(errorText(reason as Error, '无法更新已读状态。'));
    }
  }

  private async copyMessage(content: string, message?: InboxMessage): Promise<void> {
    try {
      await pushRepository.copy(content);
      this.toast('已复制');
      if (message) {
        await this.markRead(message);
      }
    } catch (reason) {
      this.toast(errorText(reason as Error, '复制失败。'));
    }
  }

  private async openLink(link: string, message?: InboxMessage): Promise<void> {
    try {
      await pushRepository.openLink(link);
      if (message) {
        await this.markRead(message);
      }
    } catch (reason) {
      this.toast(errorText(reason as Error, '无法打开链接。'));
    }
  }

  private async deleteMessage(message: InboxMessage): Promise<void> {
    if (this.deletingId.length > 0) {
      return;
    }
    this.deletingId = message.id;
    try {
      await pushRepository.delete(message);
      this.toast('已删除');
    } catch (reason) {
      this.toast(errorText(reason as Error, '暂时无法删除。'));
    } finally {
      this.deletingId = '';
    }
  }

  private async sendToComputer(): Promise<void> {
    if (this.sending || this.draftText.trim().length === 0) {
      return;
    }
    const content = this.draftText;
    this.sending = true;
    try {
      await pushRepository.sendMessage(content);
      if (this.draftText === content) {
        this.draftText = '';
      }
      this.toast('已发送到电脑');
    } catch (reason) {
      this.toast(errorText(reason as Error, '发送失败。'));
    } finally {
      this.sending = false;
    }
  }

  private toast(message: string): void {
    const options: promptAction.ShowToastOptions = { message: message, duration: 2200 };
    this.getUIContext().getPromptAction().showToast(options);
  }
}
