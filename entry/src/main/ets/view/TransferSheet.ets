// 发送端半模态：碰一碰（knockShare）+ 华为分享面板（隔空传送），把排版规则与排班数据发给附近设备
import { promptAction } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { systemShare, harmonyShare } from '@kit.ShareKit';
import { uniformTypeDescriptor as utd } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { ScheduleService } from '../service/ScheduleService';
import { payloadShareUri, SHARE_PAYLOAD_FILE } from '../model/SharePayload';
import KnockShareGuideCard, { CardRes } from '../model/KnockShareGuideCard';

@Component
export struct TransferSheetView {
  @State dayCount: number = 0;
  @State hasRules: boolean = false;
  @State rangeText: string = '';
  @State knockReady: boolean = false;
  @State sending: boolean = false;
  @State cardSwiperResources: CardRes[] = [];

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

  private getPayloadUri(): string {
    const ctx = AppStorage.get<common.UIAbilityContext>('context');
    if (ctx === undefined) {
      return '';
    }
    try {
      return payloadShareUri(ctx);
    } catch (e) {
      console.error('write payload failed:', JSON.stringify(e));
      return '';
    }
  }

  private makeSharedData(): systemShare.SharedData | null {
    const ctx = AppStorage.get<common.UIAbilityContext>('context');
    if (ctx === undefined) {
      return null;
    }
    const uri = this.getPayloadUri();
    if (uri === '') {
      return null;
    }
    return new systemShare.SharedData({
      utd: utd.UniformDataType.OBJECT,
      uri: uri,
      title: ctx.resourceManager.getStringSync($r('app.string.transfer_card_title')),
      description: ctx.resourceManager.getStringSync($r('app.string.transfer_card_desc'))
    });
  }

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
    this.refreshSummary();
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

  private refreshSummary(): void {
    const svc = ScheduleService.getInstance();
    const days = svc.getDays();
    this.dayCount = days.length;
    this.hasRules = true; // 发送端始终带上排版规则，由接收端选择是否导入
    if (days.length > 0) {
      let first = days[0].date;
      let last = days[0].date;
      for (const d of days) {
        if (d.date < first) {
          first = d.date;
        }
        if (d.date > last) {
          last = d.date;
        }
      }
      const ctx = AppStorage.get<common.UIAbilityContext>('context');
      if (ctx !== undefined) {
        this.rangeText = ctx.resourceManager
          .getStringSync($r('app.string.import_range'), first, last);
      }
    }
  }

  private shareToPanel(): void {
    const data = this.makeSharedData();
    if (data === null) {
      promptAction.showToast({ message: $r('app.string.transfer_failed') });
      return;
    }
    const ctx = AppStorage.get<common.UIAbilityContext>('context');
    if (ctx === undefined) {
      return;
    }
    const controller = new systemShare.ShareController(data);
    controller.show(ctx, {}).catch((err: BusinessError) => {
      console.error('share panel failed:', JSON.stringify(err));
      promptAction.showToast({ message: $r('app.string.transfer_failed') });
    });
  }

  build() {
    Column({ space: 12 }) {
      Text($r('app.string.transfer_knock'))
        .fontSize(18)
        .fontWeight(FontWeight.Bold)

      // 碰一碰引导卡片（照搬 video-ltsc：动图 + 描述轮播）
      KnockShareGuideCard({ cardSwiperResources: this.cardSwiperResources, isKnockSupported: this.knockReady })

      Text($r('app.string.transfer_summary', this.dayCount))
        .fontSize(13)
        .fontColor($r('sys.color.font_secondary'))
        .alignSelf(ItemAlign.Start)

      if (this.rangeText !== '') {
        Text(this.rangeText)
          .fontSize(13)
          .fontColor($r('sys.color.font_secondary'))
          .alignSelf(ItemAlign.Start)
      }

      Text($r('app.string.transfer_hint'))
        .fontSize(12)
        .fontColor($r('sys.color.font_tertiary'))
        .alignSelf(ItemAlign.Start)

      Row() {
        Text(this.knockReady ? $r('app.string.transfer_waiting') : $r('app.string.transfer_unsupported'))
          .fontSize(14)
          .fontColor(this.knockReady ? $r('sys.color.brand') : $r('sys.color.font_tertiary'))
        Blank()
        LoadingProgress()
          .width(18)
          .height(18)
          .visibility(this.sending ? Visibility.Visible : Visibility.None)
      }
      .width('100%')
      .padding(12)
      .borderRadius(12)
      .backgroundColor($r('sys.color.background_primary'))

      Button($r('app.string.transfer_open_panel'))
        .width('100%')
        .onClick(() => this.shareToPanel())
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 16 })
  }
}
