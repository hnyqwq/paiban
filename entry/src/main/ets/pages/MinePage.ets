// 第五页：我的 —— 代理提醒/数据/外观/关于（排班规则与预设排班在「排班设置」页）
import { pasteboard, BusinessError } from '@kit.BasicServicesKit';
import { promptAction, SegmentButtonV2Items, CapsuleSegmentButtonV2 } from '@kit.ArkUI';
import { common, bundleManager } from '@kit.AbilityKit';
import { updateManager } from '@kit.AppGalleryKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AlarmSettings } from '../model/ScheduleTypes';
import { ScheduleService } from '../service/ScheduleService';
import { resyncAlarms } from '../utils/CalendarReminder';
import { TransferSheetView } from '../view/TransferSheet';

function segString(res: Resource): string {
  try {
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return '';
    }
    return context.resourceManager.getStringSync(res);
  } catch (e) {
    return '';
  }
}

// 外观选择：胶囊型分段按钮（@ComponentV2）
@ComponentV2
struct AppearanceSegment {
  @Param selected: number = 0;
  @Event onSelect: (index: number) => void = (_index: number) => {};
  private items: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: segString($r('app.string.follow_system')) },
    { text: segString($r('app.string.light_mode')) },
    { text: segString($r('app.string.dark_mode')) },
  ]);

  build() {
    Row() {
      CapsuleSegmentButtonV2({
        items: this.items,
        selectedIndex: this.selected,
        onItemClicked: (index: number) => {
          this.onSelect(index);
        }
      })
    }
    .width('100%')
  }
}

// 日历显示顺序：胶囊型分段按钮（@ComponentV2，与外观选择同款）
@ComponentV2
struct WeekStartSegment {
  @Param selected: number = 0;
  @Event onSelect: (index: number) => void = (_index: number) => {};
  private items: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: segString($r('app.string.week_start_sun')) },
    { text: segString($r('app.string.week_start_mon')) },
  ]);

  build() {
    Row() {
      CapsuleSegmentButtonV2({
        items: this.items,
        selectedIndex: this.selected,
        onItemClicked: (index: number) => {
          this.onSelect(index);
        }
      })
    }
    .width('100%')
  }
}

@Component
export struct MinePage {
  scroller: Scroller = new Scroller();
  @State appearanceMode: number = 0; // 0 跟随系统 1 浅色 2 深色
  @StorageProp('isWideLayout') isWideLayout: boolean = false; // 大屏（≥lg 断点）双栏布局
  @State weekStart: number = 0; // 0 周日开始 1 周一开始
  @State alarm: AlarmSettings = new AlarmSettings();
  @State bundleName: string = '';
  @State versionName: string = '';
  private service: ScheduleService = ScheduleService.getInstance();
  @State showImportEditor: boolean = false;
  @State importText: string = '';
  @State alarmEditing: boolean = false; // 代理提醒设置编辑态：false 只读展示
  @State alarmDraft: AlarmSettings = new AlarmSettings();
  @State transferShow: boolean = false; // 碰一碰分享半模态

  // 确认导入：解析并写入，成功后广播刷新
  confirmImport(): void {
    const trimmed = this.importText.trim();
    if (trimmed === '') {
      promptAction.showToast({ message: $r('app.string.import_empty') });
      return;
    }
    try {
      if (this.service.importDays(trimmed)) {
        promptAction.showToast({ message: $r('app.string.import_success') });
        this.showImportEditor = false;
        this.importText = '';
      } else {
        promptAction.showToast({ message: $r('app.string.import_failed_len', trimmed.length) });
      }
    } catch (e) {
      // 兜底：存储/解析异常不允许抛成 JsCrash
      hilog.error(0x0000, 'testTag', 'confirmImport failed. Cause: %{public}s', JSON.stringify(e));
      promptAction.showToast({ message: $r('app.string.import_failed') });
    }
  }

  aboutToAppear(): void {
    this.appearanceMode = this.service.getAppearanceMode();
    this.weekStart = this.service.getWeekStart();
    this.alarm = this.service.getAlarmSettings();
    this.loadBundleInfo();
  }

  // 通过 bundleManager 实时读取包名与版本号
  loadBundleInfo(): void {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      this.bundleName = info.name;
      this.versionName = `${info.versionName} (${info.versionCode})`;
    } catch (e) {
      hilog.error(0x0000, 'testTag', 'Failed to load bundle info. Cause: %{public}s', JSON.stringify(e));
    }
  }

  // 保存代理提醒自定义设置，并同步到全部已添加的提醒
  saveAlarmSettings(): void {
    this.service.saveAlarmSettings(this.alarm);
    const ctx = AppStorage.get<common.UIAbilityContext>('context');
    if (ctx === undefined) {
      promptAction.showToast({ message: $r('app.string.alarm_saved') });
      return;
    }
    resyncAlarms(ctx).then(() => {
      promptAction.showToast({ message: $r('app.string.alarm_saved') });
    });
  }

  // 进入编辑态：草稿复制当前设置，取消即丢弃
  startAlarmEdit(): void {
    const d = new AlarmSettings();
    d.ringDuration = this.alarm.ringDuration;
    d.snoozeEnabled = this.alarm.snoozeEnabled;
    d.snoozeTimes = this.alarm.snoozeTimes;
    d.timeInterval = this.alarm.timeInterval;
    d.wantAgentEnabled = this.alarm.wantAgentEnabled;
    this.alarmDraft = d;
    this.alarmEditing = true;
  }

  cancelAlarmEdit(): void {
    this.alarmEditing = false;
  }

  // 保存编辑：草稿生效并同步提醒
  saveAlarmEdit(): void {
    this.alarm = this.alarmDraft;
    this.alarmEditing = false;
    this.saveAlarmSettings();
  }

  // 打开隐私协议（系统浏览器）
  openPrivacy(): void {
    const ctx = AppStorage.get<common.UIAbilityContext>('context');
    if (ctx === undefined) {
      return;
    }
    ctx.openLink('https://agreement-drcn.hispace.dbankcloud.cn/index.html?lang=zh&agreementId=2082051778836223232');
  }

  // 打开备案号官网（系统浏览器）
  openBeian(): void {
    const ctx = AppStorage.get<common.UIAbilityContext>('context');
    if (ctx === undefined) {
      return;
    }
    ctx.openLink('https://beian.miit.gov.cn');
  }

  // 打开邀请测试页（AppGallery 测试链接）
  openJoinTest(): void {
    const ctx = AppStorage.get<common.UIAbilityContext>('context');
    if (ctx === undefined) {
      return;
    }
    ctx.openLink('https://appgallery.huawei.com/apptest/7hD22mHWhmq');
  }

  exportData(): void {
    const json = JSON.stringify(this.service.getDays());
    const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, json);
    pasteboard.getSystemPasteboard().setData(data).then(() => {
      promptAction.showToast({ message: $r('app.string.exported') });
    }).catch((_err: Error) => {
      promptAction.showToast({ message: $r('app.string.export_failed') });
    });
  }

  // 检查更新（照搬 hny：AppGallery updateManager）
  checkUpdate(): void {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    updateManager.checkAppUpdate(context).then((checkResult: updateManager.CheckUpdateResult) => {
      if (checkResult.updateAvailable) {
        updateManager.showUpdateDialog(context).catch((_error: BusinessError) => {
          promptAction.showToast({ message: $r('app.string.update_dialog_failed') });
        });
      } else {
        promptAction.showToast({ message: $r('app.string.already_latest') });
      }
    }).catch((_error: BusinessError) => {
      promptAction.showToast({ message: $r('app.string.check_update_failed') });
    });
  }

  clearData(): void {
    promptAction.showDialog({
      title: $r('app.string.clear_confirm_title'),
      message: $r('app.string.clear_confirm_msg'),
      buttons: [
        { text: $r('app.string.cancel'), color: $r('sys.color.font_secondary') },
        { text: $r('app.string.btn_clear'), color: $r('sys.color.warning') }
      ]
    }).then((res) => {
      if (res.index === 1) {
        this.service.clearAll();
        promptAction.showToast({ message: $r('app.string.cleared') });
      }
    });
  }

  // 清空本周/本月/本年的班次：先确认，再按区间清（备忘与待办保留）
  clearRangeData(rangeType: number): void {
    const now = new Date();
    const pad = (n: number): string => n < 10 ? `0${n}` : `${n}`;
    const key = (d: Date): string => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
    let start: Date;
    let end: Date;
    if (rangeType === 0) {
      // 本周：按设置的周起始日推算
      const weekStart = this.service.getWeekStart();
      const offset = (now.getDay() - weekStart + 7) % 7;
      start = new Date(now.getFullYear(), now.getMonth(), now.getDate() - offset);
      end = new Date(start.getFullYear(), start.getMonth(), start.getDate() + 6);
    } else if (rangeType === 1) {
      start = new Date(now.getFullYear(), now.getMonth(), 1);
      end = new Date(now.getFullYear(), now.getMonth() + 1, 0);
    } else {
      start = new Date(now.getFullYear(), 0, 1);
      end = new Date(now.getFullYear(), 11, 31);
    }
    const startKey = key(start);
    const endKey = key(end);
    promptAction.showDialog({
      title: $r('app.string.clear_confirm_title'),
      message: this.service.str($r('app.string.range_clear_confirm_msg'), startKey, endKey),
      buttons: [
        { text: $r('app.string.cancel'), color: $r('sys.color.font_secondary') },
        { text: $r('app.string.btn_clear'), color: $r('sys.color.warning') }
      ]
    }).then((res) => {
      if (res.index === 1) {
        this.service.clearRange(startKey, endKey);
        promptAction.showToast({ message: $r('app.string.cleared') });
      }
    });
  }

  @Builder
  sectionTitle(title: Resource | string) {
    Text(title)
      .fontSize(13)
      .fontColor($r('sys.color.font_tertiary'))
      .width('100%')
      .margin({ top: 16, bottom: 6 })
  }

  // 代理提醒自定义卡片：响铃时长、贪睡开关/次数/间隔
  @Builder
  alarmCard() {
    Column() {
      if (!this.alarmEditing) {
        // 只读展示：只显示当前值，不显示输入框
        Row() {
          Text($r('app.string.alarm_ring_duration'))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .layoutWeight(1)
          Text(this.service.str($r('app.string.alarm_ring_value'), this.alarm.ringDuration))
            .fontSize(14)
            .fontColor($r('sys.color.font_secondary'))
        }
        .width('100%')
        .margin({ top: 4 })

        Row() {
          Text($r('app.string.alarm_snooze'))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .layoutWeight(1)
          Text(this.alarm.snoozeEnabled ? $r('app.string.rule_enabled') : $r('app.string.rule_disabled'))
            .fontSize(14)
            .fontColor($r('sys.color.font_secondary'))
        }
        .width('100%')
        .margin({ top: 12 })

        if (this.alarm.snoozeEnabled) {
          Row() {
            Text($r('app.string.alarm_snooze_times'))
              .fontSize(15)
              .layoutWeight(1)
            Text(`${this.alarm.snoozeTimes}`)
              .fontSize(14)
              .fontColor($r('sys.color.font_secondary'))
          }
          .width('100%')
          .margin({ top: 12 })

          Row() {
            Text($r('app.string.alarm_snooze_interval'))
              .fontSize(15)
              .layoutWeight(1)
            Text(`${this.alarm.timeInterval}`)
              .fontSize(14)
              .fontColor($r('sys.color.font_secondary'))
          }
          .width('100%')
          .margin({ top: 12 })
        }

        Row() {
          Text($r('app.string.alarm_want_agent'))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .layoutWeight(1)
          Text(this.alarm.wantAgentEnabled ? $r('app.string.rule_enabled') : $r('app.string.rule_disabled'))
            .fontSize(14)
            .fontColor($r('sys.color.font_secondary'))
        }
        .width('100%')
        .margin({ top: 12 })

        Button($r('app.string.edit'))
          .width('100%')
          .buttonStyle(ButtonStyleMode.EMPHASIZED)
          .margin({ top: 14 })
          .onClick(() => this.startAlarmEdit())
      } else {
        // 编辑态：输入框修改，贪睡次数与间隔同排
        Row() {
          Text($r('app.string.alarm_ring_duration'))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .layoutWeight(1)
          TextInput({ text: `${this.alarmDraft.ringDuration}` })
            .type(InputType.Number)
            .width(120)
            .onChange((v: string) => {
              const n = Number(v);
              this.alarmDraft.ringDuration = Number.isNaN(n) || n <= 0 ? 5 : Math.floor(n);
            })
        }
        .width('100%')
        .margin({ top: 4 })

        Row() {
          Text($r('app.string.alarm_snooze'))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.alarmDraft.snoozeEnabled })
            .onChange((isOn: boolean) => {
              this.alarmDraft.snoozeEnabled = isOn;
            })
        }
        .width('100%')
        .margin({ top: 12 })

        if (this.alarmDraft.snoozeEnabled) {
          Row({ space: 8 }) {
            Column() {
              Text($r('app.string.alarm_snooze_times'))
                .fontSize(13)
                .fontColor($r('sys.color.font_tertiary'))
                .width('100%')
                .margin({ top: 10 })
              TextInput({ text: `${this.alarmDraft.snoozeTimes}` })
                .type(InputType.Number)
                .width('100%')
                .onChange((v: string) => {
                  const n = Number(v);
                  this.alarmDraft.snoozeTimes = Number.isNaN(n) || n <= 0 ? 2 : Math.floor(n);
                })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Column() {
              Text($r('app.string.alarm_snooze_interval'))
                .fontSize(13)
                .fontColor($r('sys.color.font_tertiary'))
                .width('100%')
                .margin({ top: 10 })
              TextInput({ text: `${this.alarmDraft.timeInterval}` })
                .type(InputType.Number)
                .width('100%')
                .onChange((v: string) => {
                  const n = Number(v);
                  this.alarmDraft.timeInterval = Number.isNaN(n) || n <= 0 ? 5 : Math.floor(n);
                })
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
        }

        Row() {
          Text($r('app.string.alarm_want_agent'))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .layoutWeight(1)
          Toggle({ type: ToggleType.Switch, isOn: this.alarmDraft.wantAgentEnabled })
            .onChange((isOn: boolean) => {
              this.alarmDraft.wantAgentEnabled = isOn;
            })
        }
        .width('100%')
        .margin({ top: 12 })

        // 编辑完成：取消 / 保存
        Row({ space: 8 }) {
          Button($r('app.string.cancel'))
            .layoutWeight(1)
            .buttonStyle(ButtonStyleMode.NORMAL)
            .margin({ top: 14 })
            .onClick(() => this.cancelAlarmEdit())
          Button($r('app.string.save_rules'))
            .layoutWeight(1)
            .buttonStyle(ButtonStyleMode.EMPHASIZED)
            .margin({ top: 14 })
            .onClick(() => this.saveAlarmEdit())
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 4, bottom: 12 })
  }

  // 代理提醒区（大屏双栏时放左侧，竖屏在页面顶部）
  @Builder
  alarmSection() {
    this.sectionTitle($r('app.string.section_alarm'))
    Column() {
      this.alarmCard()
    }
    .width('100%')
    .borderRadius(12)
    .backgroundColor($r('sys.color.background_primary'))
    .border({ width: 0.5, color: $r('sys.color.comp_divider') })
  }

  // 数据/外观/关于区（大屏双栏时放右侧）
  @Builder
  otherSections() {
    this.sectionTitle($r('app.string.section_data'))
        Column() {
          Row({ space: 8 }) {
            Button($r('app.string.export_data'))
              .buttonStyle(ButtonStyleMode.NORMAL)
              .fontSize(13)
              .layoutWeight(1)
              .margin({ top: 12, bottom: 4, left: 12 })
              .onClick(() => this.exportData())
            Button($r('app.string.import_data'))
              .buttonStyle(ButtonStyleMode.NORMAL)
              .fontSize(13)
              .layoutWeight(1)
              .margin({ top: 12, bottom: 4, right: 12 })
              .onClick(() => {
                this.importText = '';
                this.showImportEditor = true;
              })
          }
          .width('100%')
          if (this.showImportEditor) {
            // 导入在主窗口内联执行：安全控件 PasteButton 在子窗口（CustomDialog）中拿不到临时授权
            Column() {
              Row() {
                PasteButton()
                  .fontSize(13)
                  .onClick((event: ClickEvent, result: PasteButtonOnClickResult) => {
                    if (result !== PasteButtonOnClickResult.SUCCESS) {
                      return;
                    }
                    try {
                      const text = pasteboard.getSystemPasteboard().getDataSync().getPrimaryText();
                      if (text !== '') {
                        this.importText = text;
                      } else {
                        promptAction.showToast({ message: $r('app.string.clipboard_empty') });
                      }
                    } catch (e) {
                      promptAction.showToast({ message: $r('app.string.clipboard_empty') });
                    }
                  })
              }
              .width('100%')
              .justifyContent(FlexAlign.Start)

              TextArea({ text: this.importText, placeholder: $r('app.string.import_hint') })
                .width('100%')
                .height(140)
                .margin({ top: 8 })
                .onChange((v: string) => {
                  this.importText = v;
                })
              Row() {
                Button($r('app.string.cancel'))
                  .buttonStyle(ButtonStyleMode.NORMAL)
                  .layoutWeight(1)
                  .onClick(() => {
                    this.showImportEditor = false;
                    this.importText = '';
                  })
                Button($r('app.string.import_data'))
                  .layoutWeight(1)
                  .margin({ left: 12 })
                  .onClick(() => this.confirmImport())
              }
              .width('100%')
              .margin({ top: 12 })
            }
            .width('calc(100% - 24vp)')
            .margin({ left: 12, right: 12, top: 8 })
          }
          // 区间清空：本周/本月/本年横排
          Row({ space: 8 }) {
            Button($r('app.string.clear_week'))
              .layoutWeight(1)
              .buttonStyle(ButtonStyleMode.NORMAL)
              .fontColor($r('sys.color.warning'))
              .margin({ left: 12 })
              .onClick(() => this.clearRangeData(0))
            Button($r('app.string.clear_month'))
              .layoutWeight(1)
              .buttonStyle(ButtonStyleMode.NORMAL)
              .fontColor($r('sys.color.warning'))
              .onClick(() => this.clearRangeData(1))
            Button($r('app.string.clear_year'))
              .layoutWeight(1)
              .buttonStyle(ButtonStyleMode.NORMAL)
              .fontColor($r('sys.color.warning'))
              .margin({ right: 12 })
              .onClick(() => this.clearRangeData(2))
          }
          .width('100%')
          .margin({ top: 8 })

          Button($r('app.string.clear_data'))
            .width('calc(100% - 24vp)')
            .buttonStyle(ButtonStyleMode.NORMAL)
            .fontColor($r('sys.color.warning'))
            .margin({ top: 8, bottom: 12, left: 12, right: 12 })
            .onClick(() => this.clearData())
        }
        .width('100%')
        .borderRadius(12)
        .backgroundColor($r('sys.color.background_primary'))
        .border({ width: 0.5, color: $r('sys.color.comp_divider') })

        this.sectionTitle($r('app.string.section_appearance'))
        Column() {
          AppearanceSegment({
            selected: this.appearanceMode,
            onSelect: (index: number) => {
              this.appearanceMode = index;
              this.service.setAppearanceMode(index);
            }
          })
            .width('calc(100% - 24vp)')
            .margin({ left: 12, right: 12, top: 12, bottom: 12 })

          Row() {
            Text($r('app.string.week_start_title'))
              .fontSize(14)
              .layoutWeight(1)
            WeekStartSegment({
              selected: this.weekStart,
              onSelect: (index: number) => {
                this.weekStart = index;
                this.service.setWeekStart(index);
              }
            })
              .layoutWeight(1)
          }
          .width('calc(100% - 24vp)')
          .alignItems(VerticalAlign.Center)
          .margin({ left: 12, right: 12, top: 4, bottom: 12 })
        }
        .width('100%')
        .borderRadius(12)
        .backgroundColor($r('sys.color.background_primary'))
        .border({ width: 0.5, color: $r('sys.color.comp_divider') })

        this.sectionTitle($r('app.string.section_about'))
        Column() {
          Row() {
            Text($r('app.string.EntryAbility_label'))
              .fontSize(15)
            Blank()
            Text(this.bundleName)
              .fontSize(15)
              .fontColor($r('sys.color.font_secondary'))
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 12, bottom: 4 })
          Row() {
            Text($r('app.string.version_label'))
              .fontSize(15)
            Blank()
            Text(this.versionName)
              .fontSize(15)
              .fontColor($r('sys.color.font_secondary'))
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 4, bottom: 4 })
          Row() {
            Text($r('app.string.check_update'))
              .fontSize(15)
            Blank()
            Text('›')
              .fontSize(16)
              .fontColor($r('sys.color.font_tertiary'))
          }
          .width('100%')
          .padding({ left: 12, right: 12, top: 4, bottom: 12 })
          .onClick(() => this.checkUpdate())
        }
        .width('100%')
        .borderRadius(12)
        .backgroundColor($r('sys.color.background_primary'))
        .border({ width: 0.5, color: $r('sys.color.comp_divider') })

        // 加入邀请测试（AppGallery 测试链接）
        Row() {
          Text($r('app.string.join_test'))
            .fontSize(15)
            .fontColor($r('sys.color.brand'))
          Blank()
          Text('›')
            .fontSize(16)
            .fontColor($r('sys.color.font_tertiary'))
        }
        .width('100%')
        .padding(12)
        .borderRadius(12)
        .backgroundColor($r('sys.color.background_primary'))
        .border({ width: 0.5, color: $r('sys.color.comp_divider') })
        .margin({ top: 12 })
        .onClick(() => this.openJoinTest())

        // 碰一碰分享排版数据
        Row() {
          Text($r('app.string.transfer_knock'))
            .fontSize(15)
            .fontColor($r('sys.color.brand'))
          Blank()
          Text('›')
            .fontSize(16)
            .fontColor($r('sys.color.font_tertiary'))
        }
        .width('100%')
        .padding(12)
        .borderRadius(12)
        .backgroundColor($r('sys.color.background_primary'))
        .border({ width: 0.5, color: $r('sys.color.comp_divider') })
        .margin({ top: 12 })
        .onClick(() => {
          this.transferShow = true;
        })
  }

  @Builder
  transferSheet() {
    TransferSheetView()
  }

  build() {
    Scroll(this.scroller) {
      Column() {
        if (this.isWideLayout) {
          // 大屏双栏：代理提醒在左，数据/外观/关于/隐私在右
          Row({ space: 8 }) {
            Column() {
              this.alarmSection()
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Column() {
              this.otherSections()
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)
          }
          .width('100%')
          .alignItems(VerticalAlign.Top)
        } else {
          this.alarmSection()
          this.otherSections()
        }

        // 页面底部：隐私协议与备案号（照搬 video 样式）
        Column() {
          Text($r('app.string.privacy_policy'))
            .fontSize(12)
            .fontColor(Color.Blue)
            .onClick(() => this.openPrivacy())

          Text((getContext(this) as common.UIAbilityContext).abilityInfo.bundleName)
            .fontSize(12)

          Text('蜀ICP备2025142744号-14A')
            .fontSize(12)
            .fontColor(Color.Blue)
            .onClick(() => this.openBeian())
        }
        .width('100%')
        .alignItems(HorizontalAlign.Center)
        .padding({ left: 10, right: 10, bottom: 20 })
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 110 })
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .align(Alignment.Top)
    .clip(false)
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    .backgroundColor($r('sys.color.background_secondary'))
    .bindSheet(this.transferShow, this.transferSheet(), {
      height: SheetSize.FIT_CONTENT,
      onWillDisappear: () => {
        this.transferShow = false;
      }
    })
  }
}