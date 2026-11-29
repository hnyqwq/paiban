import { AbilityConstant, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { display, window } from '@kit.ArkUI';
import { systemShare } from '@kit.ShareKit';
import { fileIo } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { ScheduleService } from '../service/ScheduleService';
import { QQLoginHelper } from '../common/QQLoginHelper';

const DOMAIN = 0x0000;

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onCreate');
    // 上下文供页面使用（照搬 hny）
    AppStorage.setOrCreate('context', this.context);
    // 初始化排班本地存储（含外观设置应用）
    ScheduleService.getInstance().init(this.context);
    // QQ 互联登录：冷启动回调
    QQLoginHelper.init();
    QQLoginHelper.handleResult(want);
    // 碰一碰/华为分享接收：冷启动路径
    this.handleShareWant(want);
  }

  onNewWant(want: Want): void {
    // 碰一碰/华为分享接收：热启动路径
    this.handleShareWant(want);
    // QQ 互联登录：热启动回调
    QQLoginHelper.handleResult(want);
  }

  // 解析分享数据：优先解析 paiban://transfer 深链，其次解析 text/文件负载
  private handleShareWant(want: Want): void {
    // 深链路径：paiban://transfer?d=<encodeURIComponent(JSON)>
    const uri = want.uri ?? '';
    if (uri.startsWith('paiban://transfer')) {
      const text = this.decodePayloadFromLink(uri);
      if (text !== '') {
        AppStorage.setOrCreate('share_import_payload', text);
      }
      return;
    }
    const action = want.action ?? '';
    if (action !== 'ohos.want.action.sendData' && action !== 'ohos.want.action.viewData') {
      return;
    }
    systemShare.getSharedData(want).then((data: systemShare.SharedData) => {
      const records = data.getRecords();
      for (const record of records) {
        // 文本负载（general.text）：内容即数据包 JSON
        if (record.content && record.utd === 'general.text') {
          AppStorage.setOrCreate('share_import_payload', record.content);
          return;
        }
        if (!record.uri) {
          continue;
        }
        // 文件负载（general.object）兜底：读出 JSON 文本
        try {
          const file = fileIo.openSync(record.uri, fileIo.OpenMode.READ_ONLY);
          const stat = fileIo.statSync(file.fd);
          const buf = new ArrayBuffer(stat.size);
          fileIo.readSync(file.fd, buf);
          fileIo.closeSync(file);
          const text = new util.TextDecoder('utf-8').decodeToString(new Uint8Array(buf));
          AppStorage.setOrCreate('share_import_payload', text);
          return;
        } catch (err) {
          hilog.error(DOMAIN, 'shareImport', 'read shared payload failed: %{public}s', JSON.stringify(err));
        }
      }
    }).catch((err: BusinessError) => {
      hilog.error(DOMAIN, 'shareImport', 'getSharedData failed: %{public}s', JSON.stringify(err));
    });
  }

  // 从 paiban://transfer?d=<encoded> 链接中解出数据包 JSON
  private decodePayloadFromLink(uri: string): string {
    try {
      const marker = '?d=';
      const idx = uri.indexOf(marker);
      if (idx === -1) {
        return '';
      }
      return decodeURIComponent(uri.substring(idx + marker.length));
    } catch (err) {
      hilog.error(DOMAIN, 'shareImport', 'decode payload link failed: %{public}s', JSON.stringify(err));
      return '';
    }
  }

  onDestroy(): void {
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    // Main window is created, set main page for this ability
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageCreate');

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, 'testTag', 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, 'testTag', 'Succeeded in loading the content.');
      // 键盘避让保持系统默认（照搬 hny，不显式设置）
    });

    // 窗口初始化：安全区避让（照搬 hny）
    try {
      const mainWindow = windowStage.getMainWindowSync();
      // 按保存的外观设置窗口背景色，避免深色模式下进入应用白闪（系统启动窗由 dark 资源自适应）
      const appearance = ScheduleService.getInstance().getAppearanceMode();
      if (appearance === 2) {
        mainWindow.setWindowBackgroundColor('#000000');
      } else if (appearance === 1) {
        mainWindow.setWindowBackgroundColor('#FFFFFF');
      }

      const updateTopAvoid = (): void => {
        const systemArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
        const cutoutArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
        const topPx = Math.max(systemArea.topRect.height, cutoutArea.topRect.height);
        AppStorage.setOrCreate('topRectHeight', topPx);
      };
      updateTopAvoid();
      mainWindow.on('avoidAreaChange', () => {
        updateTopAvoid();
      });

      // 断点实时监听：窗口宽度（vp）≥ 840（lg 断点）时启用大屏双栏布局
      const updateBreakpoint = (): void => {
        const densityPixels: number = display.getDefaultDisplaySync().densityPixels;
        const widthVp: number = mainWindow.getWindowProperties().windowRect.width / densityPixels;
        AppStorage.setOrCreate('isWideLayout', widthVp >= 840);
      };
      updateBreakpoint();
      mainWindow.on('windowSizeChange', () => {
        updateBreakpoint();
      });
    } catch (err) {
      hilog.error(DOMAIN, 'testTag', 'Failed to get avoid area. Cause: %{public}s', JSON.stringify(err));
    }

    // 颜色模式由 ScheduleService.init 按用户保存的外观设置应用，这里不再强制重置
  }

  onWindowStageDestroy(): void {
    // Main window is destroyed, release UI related resources
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    // Ability has brought to foreground
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    // Ability has back to background
    hilog.info(DOMAIN, 'testTag', '%{public}s', 'Ability onBackground');
  }
}