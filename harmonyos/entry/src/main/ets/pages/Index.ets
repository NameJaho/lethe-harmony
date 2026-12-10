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
  @State private copiedId: string = '';
  @State private expandedId: string = '';
  @State private draftText: string = '';
  @State private inputFocused: boolean = false;
  @State private sending: boolean = false;
  @State private sendSuccess: boolean = false;
  @State private sendPressed: boolean = false;
  @State private pulseOn: boolean = false;
  @State private bannerMessage: InboxMessage | null = null;
  private readonly scroller: Scroller = new Scroller();
  private unsubscribe?: () => void;
  private focusTimer: number = -1;
  private bannerTimer: number = -1;
  private copyTimer: number = -1;
  private sentTimer: number = -1;
  private pulseTimer: number = -1;
  private lastSeenSeq: number = -1;
  private lastFocus: number = -1;
  private visible: boolean = true;

  aboutToAppear(): void {
    this.unsubscribe = pushRepository.subscribe((state: InboxState): void => { this.updateState(state); });
    this.pulseTimer = setInterval((): void => {
      this.pulseOn = !this.pulseOn;
    }, 1100);
  }

  aboutToDisappear(): void {
    this.unsubscribe?.();
    this.clearTimers();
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
    if (this.settingsVisible) {
      this.settingsVisible = false;
      return true;
    }
    return false;
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      // 顶部柔和氛围渐变背景层
      Column()
        .width('100%')
        .height(260)
        .linearGradient({
          angle: 180,
          colors: [[$r('app.color.canvas_glow'), 0.0], [$r('app.color.canvas'), 1.0]],
        })

      // 主内容层
      Column({ space: 14 }) {
        this.header()
        if (!this.snapshot.ready) {
          Column({ space: 10 }) {
            Text('正在载入…').fontSize(14).fontColor($r('app.color.muted'))
          }
          .width('100%').padding(24).alignItems(HorizontalAlign.Center)
        } else if (this.settingsVisible) {
          Column() {
            SettingsPage({
              snapshot: this.snapshot,
              onFinished: (): void => {
                this.settingsVisible = false;
                this.toast('配置已保存并连接');
              },
            })
          }
          .width('100%').layoutWeight(1)
          .transition(
            TransitionEffect.OPACITY
              .combine(TransitionEffect.translate({ y: 20 }))
              .animation({ duration: 240, curve: Curve.EaseOut }),
          )
        } else if (this.revealed !== null) {
          this.revealCard()
        } else {
          this.inbox()
        }
      }
      .width('100%').height('100%').alignItems(HorizontalAlign.Start)

      // 顶部悬浮横幅提醒层（带弹性滑入特效）
      if (this.bannerMessage !== null) {
        this.incomingBanner(this.bannerMessage)
      }
    }
    .width('100%').height('100%')
    .backgroundColor($r('app.color.canvas'))
  }

  @Builder
  private header() {
    Row({ space: 12 }) {
      Image($r('app.media.app_icon'))
        .width(42).height(42).borderRadius(12)
        .objectFit(ImageFit.Contain)
        .shadow({ radius: 12, color: $r('app.color.pine_shadow'), offsetX: 0, offsetY: 4 })

      Column({ space: 4 }) {
        Text('Lethe Push')
          .fontSize(21).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          .letterSpacing(0.2)
        Row({ space: 6 }) {
          Stack() {
            if (this.snapshot.connection === ConnectionState.Online) {
              Circle({ width: 10, height: 10 })
                .fill($r('app.color.pine_light'))
                .opacity(this.pulseOn ? 0.12 : 0.45)
                .scale({ x: this.pulseOn ? 1.7 : 1.0, y: this.pulseOn ? 1.7 : 1.0 })
                .animation({ duration: 950, curve: Curve.EaseInOut })
            }
            Circle({ width: 7, height: 7 })
              .fill(this.snapshot.connection === ConnectionState.Online
                ? $r('app.color.pine_light') : $r('app.color.muted'))
          }
          .width(12).height(12)

          Text(this.snapshot.settings.isBound() ? this.snapshot.connection : '未配置服务器')
            .fontSize(11.5).fontWeight(FontWeight.Medium)
            .fontColor(this.snapshot.connection === ConnectionState.Online
              ? $r('app.color.accent') : $r('app.color.muted'))
        }
        .padding({ left: 8, right: 10, top: 3, bottom: 3 })
        .backgroundColor(this.snapshot.connection === ConnectionState.Online
          ? $r('app.color.pine_soft') : $r('app.color.panel'))
        .borderRadius(999)
        .border({ width: 1, color: this.snapshot.connection === ConnectionState.Online
          ? $r('app.color.pine_soft') : $r('app.color.border') })
        .onClick((): void => {
          this.revealed = null;
          this.settingsVisible = true;
        })
      }
      .alignItems(HorizontalAlign.Start).layoutWeight(1)

      Button(this.settingsVisible ? '← 返回' : '⚙ 配置')
        .backgroundColor(this.settingsVisible ? $r('app.color.panel') : $r('app.color.panel'))
        .fontColor(this.settingsVisible ? $r('app.color.ink') : $r('app.color.accent'))
        .border({ width: 1, color: $r('app.color.border') })
        .borderRadius(12)
        .height(38).padding({ left: 14, right: 14 }).fontSize(13.5).fontWeight(FontWeight.Medium)
        .shadow({ radius: 10, color: $r('app.color.shadow_color'), offsetX: 0, offsetY: 3 })
        .onClick((): void => {
          this.revealed = null;
          this.settingsVisible = !this.settingsVisible;
        })
    }
    .width('100%').padding({ left: 16, right: 16, top: 16 })
  }

  @Builder
  private inbox() {
    Column({ space: 14 }) {
      if (!this.snapshot.settings.isBound()) {
        Row({ space: 12 }) {
          Column({ space: 3 }) {
            Text('尚未连接服务器').fontSize(14.5).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
            Text('点右侧去配置地址和密钥，配置一次永久记住')
              .fontSize(12).fontColor($r('app.color.muted'))
          }
          .alignItems(HorizontalAlign.Start).layoutWeight(1)
          Button('去配置')
            .height(34).padding({ left: 14, right: 14 }).fontSize(13).fontWeight(FontWeight.Medium)
            .backgroundColor($r('app.color.pine')).fontColor(Color.White)
            .borderRadius(10)
            .onClick((): void => { this.settingsVisible = true; })
        }
        .width('100%').padding({ left: 16, right: 14, top: 13, bottom: 13 })
        .backgroundColor($r('app.color.pine_soft')).borderRadius(16)
        .border({ width: 1, color: $r('app.color.border') })
      }

      // 核心发送卡片（聚焦高光边框 + 柔和投影 + 渐变主按钮）
      Column({ space: 12 }) {
        TextArea({ text: this.draftText, placeholder: '输入内容或粘贴链接，一键推送到电脑…' })
          .width('100%')
          .constraintSize({ minHeight: 96, maxHeight: 168 })
          .backgroundColor($r('app.color.field'))
          .fontColor($r('app.color.ink'))
          .placeholderColor($r('app.color.muted'))
          .fontSize(15.5)
          .borderRadius(14)
          .padding(13)
          .border({
            width: this.inputFocused ? 1.5 : 1,
            color: this.inputFocused ? $r('app.color.pine_light') : $r('app.color.border'),
          })
          .animation({ duration: 180, curve: Curve.EaseOut })
          .onFocus((): void => { this.inputFocused = true; })
          .onBlur((): void => { this.inputFocused = false; })
          .onChange((value: string): void => { this.draftText = value; })

        Row({ space: 10 }) {
          if (this.draftText.length > 0) {
            Text(this.draftText.length.toString() + ' 字')
              .fontSize(12).fontColor($r('app.color.muted'))
            Text('清空')
              .fontSize(12).fontWeight(FontWeight.Medium).fontColor($r('app.color.muted'))
              .padding({ left: 8, right: 8, top: 4, bottom: 4 })
              .backgroundColor($r('app.color.field')).borderRadius(8)
              .onClick((): void => { this.draftText = ''; })
          } else {
            Text(this.snapshot.settings.isBound() ? '实时同步至已连接电脑' : '配置后即可跨端推送')
              .fontSize(12).fontColor($r('app.color.muted'))
          }
          Blank()
          Button(this.sending ? '发送中…' : (this.sendSuccess ? '✓ 已发送' : '发送 ↗'))
            .height(38).padding({ left: 22, right: 22 }).fontSize(14.5).fontWeight(FontWeight.Bold)
            .fontColor(Color.White)
            .backgroundColor(Color.Transparent)
            .linearGradient({
              angle: 135,
              colors: this.sendSuccess
                ? [[$r('app.color.pine_light'), 0.0], [$r('app.color.pine'), 1.0]]
                : [[$r('app.color.pine_light'), 0.0], [$r('app.color.pine_deep'), 1.0]],
            })
            .borderRadius(12)
            .shadow({ radius: 14, color: $r('app.color.pine_shadow'), offsetX: 0, offsetY: 5 })
            .opacity(!this.sending && (this.draftText.trim().length > 0 || this.sendSuccess) ? 1.0 : 0.45)
            .scale({
              x: this.sendPressed ? 0.94 : (this.sendSuccess ? 1.04 : 1.0),
              y: this.sendPressed ? 0.94 : (this.sendSuccess ? 1.04 : 1.0),
            })
            .animation({ duration: 160, curve: Curve.FastOutSlowIn })
            .enabled(!this.sending && this.draftText.trim().length > 0)
            .onTouch((event: TouchEvent): void => {
              if (event.type === TouchType.Down) {
                this.sendPressed = true;
              } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                this.sendPressed = false;
              }
            })
            .onClick((): void => { this.sendToComputer(); })
        }
        .width('100%').alignItems(VerticalAlign.Center)
      }
      .width('100%').padding(14)
      .backgroundColor($r('app.color.panel')).borderRadius(20)
      .border({ width: 1, color: $r('app.color.border') })
      .shadow({ radius: 22, color: $r('app.color.shadow_color'), offsetX: 0, offsetY: 8 })

      // 收件箱标题行
      Row({ space: 8 }) {
        Text('收件箱').fontSize(18).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
        if (this.snapshot.messages.length > 0) {
          Text(this.snapshot.messages.length.toString())
            .fontSize(11.5).fontWeight(FontWeight.Bold).fontColor($r('app.color.accent'))
            .backgroundColor($r('app.color.pine_soft'))
            .padding({ left: 8, right: 8, top: 2, bottom: 2 }).borderRadius(999)
        }
        Blank()
        if (this.snapshot.syncing) {
          Text('同步中…').fontSize(12).fontColor($r('app.color.accent'))
        } else {
          Text('下拉刷新').fontSize(12).fontColor($r('app.color.muted'))
        }
      }
      .width('100%').padding({ left: 2, right: 2 })

      if (this.snapshot.syncError.length > 0) {
        Text(this.snapshot.syncError + ' 下拉可重试。')
          .fontSize(12.5).fontColor($r('app.color.danger')).padding({ left: 4, right: 4 })
      }

      Refresh({ refreshing: this.refreshing }) {
        List({ scroller: this.scroller, space: 12 }) {
          if (this.snapshot.messages.length === 0) {
            ListItem() {
              Column({ space: 10 }) {
                Stack() {
                  Circle({ width: 52, height: 52 }).fill($r('app.color.pine_soft'))
                  Text('↗').fontSize(24).fontWeight(FontWeight.Bold).fontColor($r('app.color.accent'))
                }
                Text('等待来自电脑的消息')
                  .fontSize(16).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
                Text(this.snapshot.settings.isBound()
                  ? '电脑端发送后，顶部会立即弹出横幅提醒，支持一键复制。'
                  : '点右上角「配置」连上服务器后，即可实时互传消息。')
                  .fontSize(13).fontColor($r('app.color.muted')).textAlign(TextAlign.Center)
                  .lineHeight(20)
              }
              .alignItems(HorizontalAlign.Center).padding({ left: 24, right: 24, top: 28, bottom: 28 }).width('100%')
              .backgroundColor($r('app.color.panel')).borderRadius(18)
              .border({ width: 1, color: $r('app.color.border') })
              .shadow({ radius: 16, color: $r('app.color.shadow_color'), offsetX: 0, offsetY: 5 })
            }
          }
          ForEach(this.snapshot.messages, (message: InboxMessage) => {
            ListItem() { this.messageCard(message) }
              .transition(
                TransitionEffect.OPACITY
                  .combine(TransitionEffect.scale({ x: 0.96, y: 0.96 }))
                  .animation({ duration: 220, curve: Curve.EaseOut }),
              )
          }, (message: InboxMessage): string => message.id + (message.burnedAt ?? '') + (message.readAt ?? ''))
        }
        .width('100%').height('100%')
        .padding({ top: 2, bottom: 22 })
        .scrollBar(BarState.Auto)
      }
      .layoutWeight(1).width('100%')
      .onRefreshing((): void => { this.refreshInbox(); })
    }
    .alignItems(HorizontalAlign.Start).layoutWeight(1).width('100%').padding({ left: 16, right: 16 })
    .transition(
      TransitionEffect.OPACITY
        .combine(TransitionEffect.translate({ y: 12 }))
        .animation({ duration: 220, curve: Curve.EaseOut }),
    )
  }

  @Builder
  private messageCard(message: InboxMessage) {
    Column({ space: 8 }) {
      Row({ space: 8 }) {
        Circle({ width: 7, height: 7 })
          .fill(message.burnAfterRead ? $r('app.color.amber') : $r('app.color.pine_light'))
        Text(message.senderName)
          .fontSize(12).fontWeight(FontWeight.Bold).fontColor($r('app.color.accent'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: 140 })
        Text(timeLabel(message.createdAt)).fontSize(11.5).fontColor($r('app.color.muted')).layoutWeight(1)
        if (message.burnAfterRead) {
          Text(message.locked ? '阅后即焚' : '已焚毁').fontSize(11).fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.amber'))
            .padding({ left: 7, right: 7, top: 2, bottom: 2 })
            .backgroundColor($r('app.color.amber_soft')).borderRadius(999)
        } else if (message.readAt !== null) {
          Text('已读').fontSize(11).fontColor($r('app.color.muted'))
        }
      }
      .width('100%').alignItems(VerticalAlign.Center)

      if (message.title !== null) {
        Text(message.title)
          .fontSize(15).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
          .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }

      if (message.burnAfterRead) {
        Text(message.locked ? '点击下方解锁查看，仅可查看一次。' : '此消息的正文已销毁。')
          .fontSize(13.5).fontColor($r('app.color.amber')).lineHeight(20)
      } else {
        Text(message.content)
          .fontSize(14.5).fontColor($r('app.color.ink')).lineHeight(21)
          .maxLines(this.expandedId === message.id ? 50 : 4)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .copyOption(CopyOptions.LocalDevice)
          .onClick((): void => {
            this.expandedId = this.expandedId === message.id ? '' : message.id;
          })
      }

      Row({ space: 6 }) {
        if (message.locked) {
          Button(this.unlockingId === message.id ? '解锁中…' : '解锁查看')
            .height(30).padding({ left: 12, right: 12 }).fontSize(12.5).fontWeight(FontWeight.Medium)
            .backgroundColor($r('app.color.amber_soft')).fontColor($r('app.color.amber'))
            .borderRadius(8)
            .enabled(this.unlockingId.length === 0)
            .onClick((): void => { this.unlockMessage(message); })
        }
        if (!message.burnAfterRead) {
          Button(this.copiedId === message.id ? '✓ 已复制' : '复制')
            .height(30).padding({ left: 14, right: 14 }).fontSize(12.5).fontWeight(FontWeight.Bold)
            .fontColor(Color.White)
            .backgroundColor(Color.Transparent)
            .linearGradient({
              angle: 135,
              colors: [[$r('app.color.pine_light'), 0.0], [$r('app.color.pine'), 1.0]],
            })
            .borderRadius(8)
            .scale({
              x: this.copiedId === message.id ? 1.05 : 1.0,
              y: this.copiedId === message.id ? 1.05 : 1.0,
            })
            .animation({ duration: 160, curve: Curve.FastOutSlowIn })
            .onClick((): void => { this.copyMessage(message.content, message); })

          if (firstLink(message.content).length > 0) {
            Button('打开链接')
              .height(30).padding({ left: 11, right: 11 }).fontSize(12.5).fontWeight(FontWeight.Medium)
              .backgroundColor($r('app.color.pine_soft')).fontColor($r('app.color.accent'))
              .borderRadius(8)
              .onClick((): void => { this.openLink(firstLink(message.content), message); })
          }
          if (message.readAt === null) {
            Button('已读')
              .height(30).padding({ left: 10, right: 10 }).fontSize(12)
              .backgroundColor($r('app.color.field')).fontColor($r('app.color.muted'))
              .borderRadius(8)
              .onClick((): void => { this.markRead(message); })
          }
        }
        Blank()
        Button('删除')
          .height(30).padding({ left: 9, right: 9 }).fontSize(12)
          .backgroundColor(Color.Transparent).fontColor($r('app.color.danger'))
          .borderRadius(8)
          .enabled(this.deletingId.length === 0)
          .onClick((): void => { this.deleteMessage(message); })
      }
      .width('100%')
    }
    .width('100%').alignItems(HorizontalAlign.Start)
    .padding({ left: 14, right: 14, top: 12, bottom: 11 })
    .backgroundColor($r('app.color.panel')).borderRadius(15)
    .border({
      width: {
        left: 3.5,
        top: this.snapshot.highlightId === message.id ? 1.5 : 1,
        right: this.snapshot.highlightId === message.id ? 1.5 : 1,
        bottom: this.snapshot.highlightId === message.id ? 1.5 : 1,
      },
      color: {
        left: message.burnAfterRead ? $r('app.color.amber') : $r('app.color.pine_light'),
        top: this.snapshot.highlightId === message.id ? $r('app.color.pine_light') : $r('app.color.border'),
        right: this.snapshot.highlightId === message.id ? $r('app.color.pine_light') : $r('app.color.border'),
        bottom: this.snapshot.highlightId === message.id ? $r('app.color.pine_light') : $r('app.color.border'),
      },
    })
    .shadow({ radius: 12, color: $r('app.color.shadow_color'), offsetX: 0, offsetY: 4 })
  }

  @Builder
  private revealCard() {
    Column({ space: 14 }) {
      Text(this.revealed?.title ?? '阅后即焚')
        .fontSize(22).fontWeight(FontWeight.Bold).fontColor($r('app.color.ink'))
      Text('内容已从收件箱清除。退出此页后无法再次打开。')
        .fontSize(13.5).fontColor($r('app.color.amber'))
      Scroll() {
        Text(this.revealed?.content ?? '')
          .width('100%').fontSize(16).lineHeight(24).fontColor($r('app.color.ink'))
          .copyOption(CopyOptions.LocalDevice)
      }
      .width('100%').layoutWeight(1)
      .padding(14).backgroundColor($r('app.color.field')).borderRadius(14)

      Row({ space: 8 }) {
        Button('复制内容')
          .height(38).padding({ left: 16, right: 16 }).fontSize(14).fontWeight(FontWeight.Medium)
          .backgroundColor($r('app.color.pine_soft')).fontColor($r('app.color.accent')).borderRadius(10)
          .onClick((): void => { this.copyMessage(this.revealed?.content ?? ''); })
        if (firstLink(this.revealed?.content ?? '').length > 0) {
          Button('打开链接')
            .height(38).padding({ left: 14, right: 14 }).fontSize(14).fontWeight(FontWeight.Medium)
            .backgroundColor($r('app.color.pine_soft')).fontColor($r('app.color.accent')).borderRadius(10)
            .onClick((): void => { this.openLink(firstLink(this.revealed?.content ?? '')); })
        }
        Blank()
        Button('完成')
          .height(38).padding({ left: 20, right: 20 }).fontSize(14).fontWeight(FontWeight.Bold)
          .backgroundColor($r('app.color.pine')).fontColor(Color.White).borderRadius(10)
          .onClick((): void => { this.revealed = null; })
      }
      .width('100%')
    }
    .layoutWeight(1).width('100%').padding(18).margin({ left: 16, right: 16, bottom: 16 })
    .alignItems(HorizontalAlign.Start)
    .backgroundColor($r('app.color.panel')).borderRadius(20)
    .border({ width: 1, color: $r('app.color.border') })
    .shadow({ radius: 22, color: $r('app.color.shadow_color'), offsetX: 0, offsetY: 8 })
    .transition(
      TransitionEffect.OPACITY
        .combine(TransitionEffect.scale({ x: 0.95, y: 0.95 }))
        .animation({ duration: 220, curve: Curve.EaseOut }),
    )
  }

  @Builder
  private incomingBanner(message: InboxMessage) {
    Row() {
      Row({ space: 10 }) {
        Column()
          .width(4).height(42).borderRadius(4)
          .backgroundColor(message.burnAfterRead ? $r('app.color.amber') : $r('app.color.pine_light'))

        Column({ space: 3 }) {
          Row({ space: 6 }) {
            Circle({ width: 7, height: 7 }).fill($r('app.color.pine_light'))
            Text('来自 ' + message.senderName)
              .fontSize(12).fontWeight(FontWeight.Bold).fontColor($r('app.color.accent'))
              .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          Text(message.locked ? '收到一条阅后即焚消息，点击解锁查看' : message.content)
            .fontSize(14).fontColor($r('app.color.ink'))
            .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start).layoutWeight(1)

        if (!message.burnAfterRead) {
          Button('复制')
            .height(34).padding({ left: 14, right: 14 }).fontSize(13).fontWeight(FontWeight.Bold)
            .fontColor(Color.White)
            .backgroundColor(Color.Transparent)
            .linearGradient({
              angle: 135,
              colors: [[$r('app.color.pine_light'), 0.0], [$r('app.color.pine_deep'), 1.0]],
            })
            .borderRadius(10)
            .shadow({ radius: 10, color: $r('app.color.pine_shadow'), offsetX: 0, offsetY: 3 })
            .onClick((): void => {
              this.dismissBanner();
              this.copyMessage(message.content, message);
            })
        }
        Button('×')
          .height(32).width(32).fontSize(17)
          .backgroundColor($r('app.color.field')).fontColor($r('app.color.muted'))
          .borderRadius(10)
          .onClick((): void => { this.dismissBanner(); })
      }
      .width('100%').padding({ left: 12, right: 12, top: 12, bottom: 12 })
      .backgroundColor($r('app.color.panel')).borderRadius(16)
      .border({ width: 1.5, color: $r('app.color.pine_light') })
      .shadow({ radius: 28, color: $r('app.color.pine_shadow'), offsetX: 0, offsetY: 10 })
    }
    .width('100%').padding({ left: 14, right: 14, top: 12 })
    .transition(
      TransitionEffect.move(TransitionEdge.TOP)
        .combine(TransitionEffect.OPACITY)
        .animation({ duration: 280, curve: Curve.FastOutSlowIn }),
    )
  }

  private showBanner(message: InboxMessage): void {
    this.bannerMessage = message;
    if (this.bannerTimer >= 0) {
      clearTimeout(this.bannerTimer);
    }
    this.bannerTimer = setTimeout((): void => {
      this.bannerTimer = -1;
      this.bannerMessage = null;
    }, 9000);
  }

  private dismissBanner(): void {
    if (this.bannerTimer >= 0) {
      clearTimeout(this.bannerTimer);
      this.bannerTimer = -1;
    }
    this.bannerMessage = null;
  }

  private clearTimers(): void {
    if (this.focusTimer >= 0) {
      clearTimeout(this.focusTimer);
      this.focusTimer = -1;
    }
    if (this.bannerTimer >= 0) {
      clearTimeout(this.bannerTimer);
      this.bannerTimer = -1;
    }
    if (this.copyTimer >= 0) {
      clearTimeout(this.copyTimer);
      this.copyTimer = -1;
    }
    if (this.sentTimer >= 0) {
      clearTimeout(this.sentTimer);
      this.sentTimer = -1;
    }
    if (this.pulseTimer >= 0) {
      clearInterval(this.pulseTimer);
      this.pulseTimer = -1;
    }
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
      if (message) {
        this.copiedId = message.id;
        if (this.copyTimer >= 0) {
          clearTimeout(this.copyTimer);
        }
        this.copyTimer = setTimeout((): void => {
          this.copyTimer = -1;
          this.copiedId = '';
        }, 1600);
      }
      this.toast('✓ 已复制到剪贴板');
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
    if (!this.snapshot.settings.isBound()) {
      this.toast('请先配置服务器地址与密钥');
      this.settingsVisible = true;
      return;
    }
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
      this.sendSuccess = true;
      if (this.sentTimer >= 0) {
        clearTimeout(this.sentTimer);
      }
      this.sentTimer = setTimeout((): void => {
        this.sentTimer = -1;
        this.sendSuccess = false;
      }, 1300);
      this.toast('✓ 已发送到电脑');
    } catch (reason) {
      this.toast(errorText(reason as Error, '发送失败。'));
    } finally {
      this.sending = false;
    }
  }

  private toast(message: string): void {
    const options: promptAction.ShowToastOptions = { message: message, duration: 2000 };
    this.getUIContext().getPromptAction().showToast(options);
  }
}
