// 云端同步服务：通过星河通行证 app-data 接口同步排班规则与排班计划
// 返回状态码，由 UI 层映射为本地化文案
import dataPreferences from '@ohos.data.preferences';
import { common } from '@kit.AbilityKit';
import { HttpHelper, HttpResponse } from '../common/HttpHelper'
import { ScheduleService } from './ScheduleService'

export const CLOUD_APP_ID: string = 'paiban'

export class CloudSync {
  // 记录最近一次同步成功时间
  static saveLastSyncTime(): void {
    try {
      const context = AppStorage.get<common.UIAbilityContext>('context');
      if (context === undefined) {
        return;
      }
      const store = dataPreferences.getPreferencesSync(context, { name: 'account_state' });
      store.putSync('last_sync_time', Date.now());
      store.flush();
    } catch (e) {
      console.error('saveLastSyncTime error: ' + (e as Error).message);
    }
  }

  // 读取最近同步时间（格式化文本，从未同步返回空串）
  static getLastSyncTimeText(): string {
    try {
      const context = AppStorage.get<common.UIAbilityContext>('context');
      if (context === undefined) {
        return '';
      }
      const store = dataPreferences.getPreferencesSync(context, { name: 'account_state' });
      const ts = store.getSync('last_sync_time', 0) as number;
      if (ts <= 0) {
        return '';
      }
      const d = new Date(ts);
      const p = (n: number): string => n < 10 ? '0' + n : '' + n;
      return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())} ${p(d.getHours())}:${p(d.getMinutes())}`;
    } catch (e) {
      return '';
    }
  }

  // 上传全部排班数据：逐项判空，本地为空的项不上传（保留云端数据，避免空数据覆盖）
  // 返回：0 成功；1 排班计划失败；2 排班规则失败；3 预设排班失败；4 本地暂无数据
  static async uploadAll(service: ScheduleService): Promise<number> {
    const hasDays: boolean = service.hasDays();
    const hasRules: boolean = service.hasConfiguredRules();
    const hasPresets: boolean = service.hasStoredPresets();
    if (!hasDays && !hasRules && !hasPresets) {
      return 4;
    }
    if (hasDays) {
      const daysJson: string = JSON.stringify(service.getDays());
      const r1: HttpResponse = await HttpHelper.put(`/app-data/schedule_days`,
        { 'appId': CLOUD_APP_ID, 'value': daysJson } as Record<string, Object>);
      if (r1.code !== 200) {
        return 1;
      }
    }
    if (hasRules) {
      const rulesJson: string = JSON.stringify(service.getRules());
      const r2: HttpResponse = await HttpHelper.put(`/app-data/shift_rules`,
        { 'appId': CLOUD_APP_ID, 'value': rulesJson } as Record<string, Object>);
      if (r2.code !== 200) {
        return 2;
      }
    }
    if (hasPresets) {
      const presetsJson: string = JSON.stringify(service.getPresets());
      const r3: HttpResponse = await HttpHelper.put(`/app-data/preset_shifts`,
        { 'appId': CLOUD_APP_ID, 'value': presetsJson } as Record<string, Object>);
      if (r3.code !== 200) {
        return 3;
      }
    }
    CloudSync.saveLastSyncTime();
    return 0;
  }

  // 从云端下载并覆盖本地数据：0 成功；1 云端暂无数据；2 失败
  static async downloadAll(service: ScheduleService): Promise<number> {
    let downloaded = 0;
    const r1: HttpResponse = await HttpHelper.get(`/app-data/schedule_days?appId=${CLOUD_APP_ID}`);
    if (r1.code === 200 && r1.data !== undefined) {
      const value: string = CloudSync.extractValue(r1.data);
      if (value.length > 0 && service.importDays(value)) {
        downloaded++;
      }
    } else if (r1.code !== 200) {
      return 2;
    }
    const r2: HttpResponse = await HttpHelper.get(`/app-data/shift_rules?appId=${CLOUD_APP_ID}`);
    if (r2.code === 200 && r2.data !== undefined) {
      const value: string = CloudSync.extractValue(r2.data);
      if (value.length > 0 && service.importRules(value)) {
        downloaded++;
      }
    } else if (r2.code !== 200) {
      return 2;
    }
    const r3: HttpResponse = await HttpHelper.get(`/app-data/preset_shifts?appId=${CLOUD_APP_ID}`);
    if (r3.code === 200 && r3.data !== undefined) {
      const value: string = CloudSync.extractValue(r3.data);
      if (value.length > 0) {
        try {
          service.savePresets(JSON.parse(value));
          downloaded++;
        } catch (e) {
          // 预设格式异常时跳过
        }
      }
    }
    if (downloaded === 0) {
      return 1;
    }
    CloudSync.saveLastSyncTime();
    return 0;
  }

  private static extractValue(data: Object): string {
    const record: Record<string, Object> = data as Record<string, Object>;
    const val: Object | undefined = record['value'];
    return (typeof val === 'string' ? val as string : '');
  }
}
