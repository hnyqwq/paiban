// 接收端半模态：展示碰一碰/华为分享收到的排版数据预览，并按范围选择导入
import { promptAction } from '@kit.ArkUI';
import { DayEntry, ShiftRules, dateKey } from '../model/ScheduleTypes';
import { ScheduleService } from '../service/ScheduleService';
import { SharePayload, PAYLOAD_APP_ID } from '../model/SharePayload';

// 接收到的数据包摘要
class PayloadSummary {
  days: DayEntry[] = [];
  rules: ShiftRules | null = null;
  dayCount: number = 0;
  hasRules: boolean = false;
  firstDate: string = '';
  lastDate: string = '';
}

@Component
export struct ImportSheetView {
  // EntryAbility 收到分享后写入 AppStorage 的数据包 JSON
  @StorageLink('share_import_payload') @Watch('onPayloadChanged') payloadText: string = '';
  @State show: boolean = false;
  @State choice: number = 1; // 1 本月 2 本星期 3 全部 4 仅规则
  @State summary: PayloadSummary = new PayloadSummary();

  private svc: ScheduleService = ScheduleService.getInstance();

  onPayloadChanged(): void {
    if (this.payloadText === '') {
      this.show = false;
      return;
    }
    this.summary = this.parsePayload(this.payloadText);
    // 数据包里既无排班也无规则时不弹窗
    this.show = this.summary.dayCount > 0 || this.summary.hasRules;
    this.choice = 1;
  }

  private parsePayload(text: string): PayloadSummary {
    const result = new PayloadSummary();
    let raw: SharePayload | null = null;
    try {
      raw = JSON.parse(text) as SharePayload;
    } catch (e) {
      return result;
    }
    if (raw === null || raw.app !== PAYLOAD_APP_ID) {
      return result;
    }
    if (raw.days !== undefined && raw.days !== null) {
      const days = this.svc.parseDaysJson(JSON.stringify(raw.days));
      if (days !== null && days.length > 0) {
        result.days = days;
        result.dayCount = days.length;
        result.firstDate = days[0].date;
        result.lastDate = days[0].date;
        for (const d of days) {
          if (d.date < result.firstDate) {
            result.firstDate = d.date;
          }
          if (d.date > result.lastDate) {
            result.lastDate = d.date;
          }
        }
      }
    }
    if (raw.rules !== undefined && raw.rules !== null) {
      result.rules = raw.rules;
      result.hasRules = true;
    }
    return result;
  }

  // 按导入范围过滤：1 本月 2 本星期 3 全部
  private filterDays(mode: number): DayEntry[] {
    if (mode === 3) {
      return this.summary.days;
    }
    const now = new Date();
    let first: Date;
    let last: Date;
    if (mode === 1) {
      first = new Date(now.getFullYear(), now.getMonth(), 1);
      last = new Date(now.getFullYear(), now.getMonth() + 1, 0);
    } else {
      // 本星期：跟随日历周起始设置（0 周日 1 周一）
      const weekStart = this.svc.getWeekStart();
      const diff = (now.getDay() - weekStart + 7) % 7;
      first = new Date(now.getFullYear(), now.getMonth(), now.getDate() - diff);
      last = new Date(first.getFullYear(), first.getMonth(), first.getDate() + 6);
    }
    const startKey = dateKey(first.getFullYear(), first.getMonth() + 1, first.getDate());
    const endKey = dateKey(last.getFullYear(), last.getMonth() + 1, last.getDate());
    return this.summary.days.filter((d: DayEntry) => d.date >= startKey && d.date <= endKey);
  }

  private doImport(): void {
    if (this.choice === 4) {
      if (this.summary.rules !== null) {
        this.svc.saveRules(this.summary.rules);
      }
    } else {
      const part = this.filterDays(this.choice);
      if (part.length === 0) {
        promptAction.showToast({ message: $r('app.string.import_empty_range') });
        return;
      }
      this.svc.mergeDays(part);
    }
    promptAction.showToast({ message: $r('app.string.import_done') });
    AppStorage.setOrCreate('share_import_payload', '');
    this.show = false;
  }

  @Builder
  optionRow(id: number, label: Resource, enabled: boolean) {
    Row() {
      Checkbox()
        .select(this.choice === id)
        .width(18)
        .height(18)
        .margin({ right: 10 })
        .onChange((value: boolean) => {
          if (enabled && value) {
            this.choice = id;
          }
        })
      Text(label)
        .fontSize(15)
        .fontColor(enabled ? $r('sys.color.font_primary') : $r('sys.color.font_tertiary'))
      Blank()
    }
    .width('100%')
    .padding(12)
    .borderRadius(12)
    .backgroundColor($r('sys.color.background_primary'))
    .opacity(enabled ? 1 : 0.5)
    .onClick(() => {
      if (enabled) {
        this.choice = id;
      }
    })
  }

  @Builder
  titleRow() {
    Column() {
      Text($r('app.string.import_title'))
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
      Divider()
        .color($r('sys.color.comp_divider'))
        .margin({ top: 12 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ bottom: 4 })
  }

  @Builder
  sheetContent() {
    Column({ space: 12 }) {
      this.titleRow()

      Text($r('app.string.import_from'))
        .fontSize(13)
        .fontColor($r('sys.color.font_secondary'))
        .alignSelf(ItemAlign.Start)

      // 预览：收到的内容概况
      Column({ space: 6 }) {
        if (this.summary.hasRules) {
          Text($r('app.string.import_has_rules'))
            .fontSize(13)
            .fontColor($r('sys.color.font_primary'))
        }
        if (this.summary.dayCount > 0) {
          Text($r('app.string.import_summary_days', this.summary.dayCount))
            .fontSize(13)
            .fontColor($r('sys.color.font_primary'))
          Text($r('app.string.import_range', this.summary.firstDate, this.summary.lastDate))
            .fontSize(12)
            .fontColor($r('sys.color.font_tertiary'))
        }
      }
      .width('100%')
      .padding(12)
      .borderRadius(12)
      .backgroundColor($r('sys.color.background_primary'))
      .alignItems(HorizontalAlign.Start)

      Text($r('app.string.import_choose'))
        .fontSize(13)
        .fontColor($r('sys.color.font_secondary'))
        .alignSelf(ItemAlign.Start)

      this.optionRow(1, $r('app.string.import_month'), this.summary.dayCount > 0)
      this.optionRow(2, $r('app.string.import_week'), this.summary.dayCount > 0)
      this.optionRow(3, $r('app.string.import_all'), this.summary.dayCount > 0)
      this.optionRow(4, $r('app.string.import_rules'), this.summary.hasRules)

      Button($r('app.string.import_confirm'))
        .width('100%')
        .onClick(() => this.doImport())
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 16 })
  }

  build() {
    Column()
      .width(1)
      .height(1)
      .bindSheet(this.show, this.sheetContent(), {
        height: SheetSize.FIT_CONTENT,
        onWillDisappear: () => {
          this.show = false;
        }
      })
  }
}
