// 碰一碰分享外放区：引导卡片轮播 + 碰一碰监听 + 分享面板入口（页面底部直接展示，非半模态）
import { promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { systemShare, harmonyShare } from '@kit.ShareKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { ScheduleService } from '../service/ScheduleService';
import { buildPayloadJson } from '../model/SharePayload';
import KnockShareGuideCard, { CardRes } from '../model/KnockShareGuideCard';

@Component
export struct KnockShareSection {
  @State dayCount: number = 0;
  @State knockReady: boolean = false;
  @State sending: boolean = false;
  @State shareChoice: number = 1; // 分享范围：1 本月 2 本星期 3 全部 4 仅规则 5 日期段
  @State shareStart: Date = new Date(); // 日期段起始
  @State shareEnd: Date = new Date(); // 日期段结束
  @State shareExpanded: boolean = false; // 分享选项默认收起，点击展开
  @State cardSwiperResources: CardRes[] = [];

  private knockCallback = (target: harmonyShare.SharableTarget) => {
    const data = this.makeSharedData();
    if (data === null) {
      target.reject(harmonyShare.SharableErrorCode.NO_CONTENT_ERROR);
      return;
    }
    this.sending = true;
    // 碰一碰回调需尽快发送，超过 3 秒可能失败
    target.share(data).then(() => {
      this.sending = false;
      promptAction.showToast({ message: $r('app.string.transfer_sent') });
    }).catch((err: BusinessError) => {
      this.sending = false;
      console.error('knock share failed:', JSON.stringify(err));
    });
  };

  aboutToAppear(): void {
    this.dayCount = ScheduleService.getInstance().getDays().length;
    this.cardSwiperResources = this.getCardSwiperResources();
    try {
      harmonyShare.on('knockShare', this.knockCallback);
      this.knockReady = true;
    } catch (e) {
      console.error('register knockShare failed:', JSON.stringify(e));
    }
  }

  aboutToDisappear(): void {
    try {
      harmonyShare.off('knockShare', this.knockCallback);
    } catch (e) {
      console.error('unregister knockShare failed:', JSON.stringify(e));
    }
  }

  // 碰一碰引导卡片（照搬 video-ltsc）
  private getCardSwiperResources(): CardRes[] {
    return [
      {
        title: $r('app.string.phone_can_knock_share'),
        text: $r('app.string.knock_guide_phone_hos5'),
        urlPrefix: 'https://app.hnyqwq.cn/hvideo/knock/knock_share_guide_phone_',
        framesCount: 128,
        startDelay: 50,
        stopDelay: 500,
      },
      {
        title: $r('app.string.phone_to_pc_can_knock_share'),
        text: $r('app.string.knock_guide_phone_hos6'),
        urlPrefix: 'https://app.hnyqwq.cn/hvideo/knock/knock_share_guide_pc_',
        framesCount: 104,
        startDelay: 50,
        stopDelay: 50,
      },
      {
        title: $r('app.string.pc_to_phone_can_knock_share'),
        text: $r('app.string.knock_guide_pc_hos6'),
        urlPrefix: 'https://app.hnyqwq.cn/hvideo/knock/knock_share_guide_pc_pull_',
        framesCount: 150,
        startDelay: 500,
        stopDelay: 1000,
      },
    ];
  }

  private makeSharedData(): systemShare.SharedData | null {
    const ctx = AppStorage.get<common.UIAbilityContext>('context');
    if (ctx === undefined) {
      return null;
    }
    try {
      // 以深链传输（照搬 video-ltsc 链接分享模式）：接收端 skills 匹配 paiban:// scheme 直接拉起
      const link = `paiban://transfer?d=${encodeURIComponent(buildPayloadJson(this.shareChoice, this.fmtDate(this.shareStart), this.fmtDate(this.shareEnd)))}`;
      return new systemShare.SharedData({
        utd: utd.UniformDataType.HYPERLINK,
        content: link,
        title: ctx.resourceManager.getStringSync($r('app.string.transfer_card_title')),
        description: ctx.resourceManager.getStringSync($r('app.string.transfer_card_desc'))
      });
    } catch (e) {
      console.error('build payload failed:', JSON.stringify(e));
      return null;
    }
  }

  private shareToPanel(): void {
    const ctx = AppStorage.get<common.UIAbilityContext>('context');
    if (ctx === undefined) {
      return;
    }
    const data = this.makeSharedData();
    if (data === null) {
      promptAction.showToast({ message: $r('app.string.transfer_failed') });
      return;
    }
    const controller = new systemShare.ShareController(data);
    controller.show(ctx, {}).catch((err: BusinessError) => {
      console.error('share panel failed:', JSON.stringify(err));
      promptAction.showToast({ message: $r('app.string.transfer_failed') });
    });
  }

  // 指定日期文本（yyyy-MM-dd，与数据包日期键一致）
  private fmtDate(d: Date): string {
    const p = (n: number): string => n < 10 ? '0' + n : '' + n;
    return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`;
  }

  // 依次选起始与结束日期：起始确认后立即弹结束选择
  private showRangePickers(): void {
    this.getUIContext().showDatePickerDialog({
      start: new Date(2000, 0, 1),
      end: new Date(2100, 11, 31),
      selected: this.shareStart,
      onDateAccept: (start: Date) => {
        this.shareStart = start;
        this.getUIContext().showDatePickerDialog({
          start: start,
          end: new Date(2100, 11, 31),
          selected: this.shareEnd < start ? start : this.shareEnd,
          onDateAccept: (end: Date) => {
            this.shareEnd = end < start ? start : end;
            this.shareChoice = 5;
          }
        });
      }
    });
  }

  @Builder
  shareOptionRow(id: number, label: Resource, dateText: string) {
    Row() {
      Checkbox()
        .select(this.shareChoice === id)
        .width(18)
        .height(18)
        .margin({ right: 10 })
        .onChange((value: boolean) => {
          if (value) {
            this.shareChoice = id;
            if (id === 5) {
              this.showRangePickers();
            }
          }
        })
      Text(label)
        .fontSize(15)
        .fontColor($r('sys.color.font_primary'))
      if (dateText.length > 0) {
        Text(dateText)
          .fontSize(13)
          .fontColor($r('sys.color.font_secondary'))
          .margin({ left: 8 })
      }
      Blank()
    }
    .width('100%')
    .padding(12)
    .borderRadius(12)
    .backgroundColor($r('sys.color.background_primary'))
    .border({ width: 0.5, color: $r('sys.color.comp_divider') })
    .onClick(() => {
      this.shareChoice = id;
      if (id === 5) {
        this.showRangePickers();
      }
    })
  }

  build() {
    Column({ space: 12 }) {
      KnockShareGuideCard({ cardSwiperResources: this.cardSwiperResources, isKnockSupported: this.knockReady })

      Text(this.shareExpanded ? $r('app.string.share_collapse') : $r('app.string.share_expand'))
        .fontSize(13)
        .fontColor('#0A59F7')
        .onClick(() => {
          this.shareExpanded = !this.shareExpanded;
        })

      if (this.shareExpanded) {
        Text($r('app.string.share_range_choose'))
          .fontSize(13)
          .fontColor($r('sys.color.font_secondary'))
          .alignSelf(ItemAlign.Start)

        this.shareOptionRow(1, $r('app.string.share_month'), '')
        this.shareOptionRow(2, $r('app.string.share_week'), '')
        this.shareOptionRow(3, $r('app.string.share_all'), '')
        this.shareOptionRow(4, $r('app.string.share_rules'), '')
        this.shareOptionRow(5, $r('app.string.share_pick_date'),
        this.fmtDate(this.shareStart) + ' ~ ' + this.fmtDate(this.shareEnd))

        Row() {
          Text($r('app.string.transfer_unsupported'))
            .fontSize(14)
            .fontColor($r('sys.color.font_tertiary'))
          Blank()
          LoadingProgress()
            .width(18)
            .height(18)
        }
        .width('100%')
        .padding(12)
        .borderRadius(12)
        .backgroundColor($r('sys.color.background_primary'))
        .visibility(this.knockReady && !this.sending ? Visibility.None : Visibility.Visible)

        Button($r('app.string.transfer_open_panel'))
          .width('100%')
          .onClick(() => this.shareToPanel())
      }
    }
    .width('100%')
    .margin({ top: 12 })
  }
}
