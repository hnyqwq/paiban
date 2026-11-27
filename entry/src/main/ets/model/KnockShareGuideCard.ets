// 碰一碰分享引导卡片（照搬 video-ltsc：动图帧从网络加载，ImageAnimator 循环播放）
import { image } from '@kit.ImageKit';
import { http } from '@kit.NetworkKit';
import { LengthMetrics } from '@kit.ArkUI';
import { resourceManager } from '@kit.LocalizationKit';
import KnockShareGuideIcon from './KnockShareGuideIcon';

const GUIDE_CARD_MULTIPLE_MIN_HEIGHT = 90;
const GUIDE_CARD_SINGLE_MIN_HEIGHT = 80;

export interface CardRes {
  text: ResourceStr;
  title?: ResourceStr;
  urlPrefix: string;
  framesCount: number;
  fps?: number; // default 30
  startDelay?: number; // default 0
  stopDelay?: number; // default 0
}

@Reusable
@Component
export struct KnockShareSingleGuideCard {
  @Prop running: boolean = false;
  @Require res: CardRes;
  @Require minHeight: number;
  @Require hasIndicator: boolean;
  @Prop isKnockSupported: boolean = true;
  @State animReady: boolean = false;
  private animFrames: ImageFrameInfo[] = [];
  private staticFrame: ImageFrameInfo[] = [];

  aboutToAppear(): void {
    this.loadPixels().then(() => {
      this.animReady = true;
    });
  }

  aboutToDisappear(): void {
    // 释放所有动画帧的PixelMap资源，防止内存泄露
    this.releaseAnimFrames();
  }

  // 释放动画帧资源
  private releaseAnimFrames(): void {
    for (let frame of this.animFrames) {
      if (frame.src && typeof frame.src !== 'string') {
        try {
          (frame.src as PixelMap).release();
        } catch (e) {
          console.error(`Failed to release PixelMap: ${e}`);
        }
      }
    }
    this.animFrames = [];
    this.animReady = false;
  }

  @Builder
  tipTextsBuilder() {
    Column({ space: 2 }) {
      Row({ space: 6 }) {
        KnockShareGuideIcon({ iconSize: 14 })
        Text(this.res.title)
          .textAlign(TextAlign.Start)
          .fontColor($r('sys.color.font_primary'))
          .fontSize($r('sys.float.Body_M'))
          .fontWeight(FontWeight.Medium)
          .lineHeight(19)
          .maxFontScale(1)
          .layoutWeight(1)
      }
      Text() {
        Span(this.res.text)
          .fontColor($r('sys.color.font_secondary'))
          .fontWeight(FontWeight.Regular)
      }
      .fontSize(12)
      .minFontSize(10)
      .maxFontSize(12)
      .lineHeight(16)
      .maxLines(3)
      .maxFontScale(1)
      .wordBreak(WordBreak.BREAK_WORD)
      .textAlign(TextAlign.Start)
      .width('100%')
    }
    .alignItems(HorizontalAlign.Start)
    .padding({
      start: LengthMetrics.vp(16),
      top: LengthMetrics.vp(12),
      bottom: LengthMetrics.vp(this.hasIndicator ? 24 : 12)
    })
    .id('tips_container')
    .alignRules({
      left: { anchor: '__container__', align: HorizontalAlign.Start },
      right: { anchor: '__container__', align: HorizontalAlign.End },
    })
    .margin({ end: LengthMetrics.vp(this.minHeight * 1.5) })
    .constraintSize({ minHeight: this.minHeight })
    .zIndex(1)
  }

  @Builder
  animSurfaceBuilder() {
    ImageAnimator()
      .images(this.animReady ? this.animFrames : this.staticFrame)
      .aspectRatio(1.5)
      .state(AnimationStatus.Running)
      .iterations(-1)
      .id('knock_share_guide_anim')
      .alignRules({
        center: { anchor: 'tips_container', align: VerticalAlign.Center },
        right: { anchor: '__container__', align: HorizontalAlign.End },
      })
      .margin(0)
      .height(this.minHeight)
      .state((this.animReady && this.running) ? AnimationStatus.Running : AnimationStatus.Paused)
      .accessibilityLevel('no')
  }

  build() {
    RelativeContainer() {
      this.tipTextsBuilder()
      this.animSurfaceBuilder()
    }
    .borderRadius(8)
    .backgroundColor(this.getColor($r('sys.color.icon_primary'), 0.02))
    .borderWidth(1)
    .borderColor(this.getColor($r('sys.color.icon_primary'), 0.05))
    .clip(true)
    .height('auto')
    .margin({ left: 16, right: 16 })
  }

  private getColor(res: resourceManager.Resource, opacity?: number): resourceManager.Resource | number {
    if (!opacity) {
      return res;
    }
    const uiContext: UIContext = this.getUIContext();
    const contextFaker: Context = uiContext.getHostContext() as Context;
    try {
      let color = contextFaker.resourceManager.getColorSync(res.id);
      if (opacity !== undefined && opacity >= 0 && opacity <= 1) {
        let alpha = 0xFF & ((color & 0xFF000000) >> 24);
        // 在原有透明度基础上进行opacity计算
        alpha = Math.floor(alpha * opacity);
        color = (alpha << 24) | (color & 0x00FFFFFF);
      }
      return color;
    } catch (error) {
      console.error(`getColorSync error. Code: ${error?.code}, message: ${error?.message}`);
      return res;
    }
  }

  private async loadPixels(): Promise<void> {
    const tasks: Promise<ImageFrameInfo>[] = [];
    for (let i = 1; i <= this.res.framesCount; i++) {
      tasks.push(this.loadByNetwork(i));
    }
    this.animFrames = await Promise.all(tasks);
  }

  private async loadByNetwork(index: number): Promise<ImageFrameInfo> {
    const url = this.getUrl(index);
    let src: string | PixelMap = url;
    let imageSource: image.ImageSource | undefined = undefined;

    try {
      const httpRequest = http.createHttp();
      const response = await httpRequest.request(url, {
        method: http.RequestMethod.GET,
        connectTimeout: 10000,
        readTimeout: 10000,
      });

      if (response.responseCode === 200 && response.result instanceof ArrayBuffer) {
        imageSource = image.createImageSource(response.result);
        src = await imageSource.createPixelMapUsingAllocator({}, image.AllocatorType.DMA);
      }
      httpRequest.destroy();
    } catch (err) {
      console.error(`Failed to load by network: ${err?.code}, ${err?.message}`);
    } finally {
      imageSource?.release();
    }

    return {
      src: src,
      duration: Math.floor(1000 / (this.res.fps ?? 30)) +
        (index === 1 ? (this.res.startDelay ?? 0) : (index === this.res.framesCount ? (this.res.stopDelay ?? 0) : 0)),
    };
  }

  private getUrl(index: number): string {
    return `${this.res.urlPrefix}${(index).toString().padStart(2, '0')}.png`;
  }
}

@Component
export default struct KnockShareGuideCard {
  @Require cardSwiperResources: CardRes[];
  @Prop isKnockSupported: boolean = true;
  @Provide swiperIndex: number = 0;

  @Builder
  indicatorBuilder() {
    IndicatorComponent()
  }

  build() {
    if (!this.cardSwiperResources || this.cardSwiperResources.length === 0) {
      // 如果没有卡片资源,不渲染任何内容
      Column() {
        Text($r('app.string.card_resource_loading'))
          .fontSize(12)
          .fontColor('#999999')
      }
      .width('100%')
      .height(100)
    } else if (this.cardSwiperResources.length === 1) {
      KnockShareSingleGuideCard({
        running: true,
        res: this.cardSwiperResources[0],
        minHeight: GUIDE_CARD_SINGLE_MIN_HEIGHT,
        hasIndicator: false,
        isKnockSupported: this.isKnockSupported,
      })
        .width('100%')
    } else {
      Stack({ alignContent: Alignment.Bottom }) {
        Swiper() {
          ForEach(this.cardSwiperResources, (item: CardRes, index: number) => {
            KnockShareSingleGuideCard({
              running: this.swiperIndex === index,
              res: item,
              minHeight: GUIDE_CARD_MULTIPLE_MIN_HEIGHT,
              hasIndicator: true,
              isKnockSupported: this.isKnockSupported,
            })
          })
        }
        .constraintSize({ minHeight: GUIDE_CARD_MULTIPLE_MIN_HEIGHT })
        .width('100%')
        .zIndex(2)
        .onChange(index => {
          this.swiperIndex = index;
        })
        .autoPlay(true)
        .interval(7000)
        .loop(true)
        .indicator(false)
        .itemSpace(12)

        Row() {
          ForEach(this.cardSwiperResources, (item: CardRes, index: number) => {
            Circle()
              .width(6)
              .height(6)
              .fill(index === this.swiperIndex ? 0xFF007DFF : 0xFFCCCCCC)
              .margin({ left: 4, right: 4 })
          })
        }
        .height(24)
        .width('100%')
        .zIndex(3)
        .padding(0)
        .justifyContent(FlexAlign.Center)
      }
    }
  }
}
