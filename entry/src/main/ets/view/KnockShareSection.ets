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
      const link = `paiban://transfer?d=${encodeURIComponent(buildPayloadJson())}`;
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

  build() {
    Column({ space: 12 }) {
      KnockShareGuideCard({ cardSwiperResources: this.cardSwiperResources, isKnockSupported: this.knockReady })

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
    .margin({ top: 12 })
  }
}
