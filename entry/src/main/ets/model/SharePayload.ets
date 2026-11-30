// 碰一碰/华为分享传输的数据包：排班规则 + 排班数据（以 JSON 文本负载经 Share Kit 传输）
import { DayEntry, ShiftRules, dateKey } from './ScheduleTypes';
import { ScheduleService } from '../service/ScheduleService';

// 与对端约定的数据包标识
export const PAYLOAD_APP_ID = 'paiban';

export class SharePayload {
  app: string = PAYLOAD_APP_ID;
  ver: number = 1;
  rules: ShiftRules | null = null; // 排班规则（可能为空）
  days: DayEntry[] = [];           // 排班数据（可能为空数组）
}

// 按分享范围过滤：1 本月 2 本星期 3 全部（与接收端导入范围一致）
export function filterDaysByMode(days: DayEntry[], mode: number): DayEntry[] {
  if (mode === 3) {
    return days;
  }
  const svc = ScheduleService.getInstance();
  const now = new Date();
  let first: Date;
  let last: Date;
  if (mode === 1) {
    first = new Date(now.getFullYear(), now.getMonth(), 1);
    last = new Date(now.getFullYear(), now.getMonth() + 1, 0);
  } else {
    // 本星期：跟随日历周起始设置（0 周日 1 周一）
    const weekStart = svc.getWeekStart();
    const diff = (now.getDay() - weekStart + 7) % 7;
    first = new Date(now.getFullYear(), now.getMonth(), now.getDate() - diff);
    last = new Date(first.getFullYear(), first.getMonth(), first.getDate() + 6);
  }
  const startKey = dateKey(first.getFullYear(), first.getMonth() + 1, first.getDate());
  const endKey = dateKey(last.getFullYear(), last.getMonth() + 1, last.getDate());
  return days.filter((d: DayEntry) => d.date >= startKey && d.date <= endKey);
}

// 构造数据包 JSON（文本负载，总量需 ≤200KB，Share Kit IPC 上限）
// mode：1 本月 2 本星期 3 全部 4 仅规则 5 日期段（rangeStart/rangeEnd=yyyy-MM-dd）
export function buildPayloadJson(mode: number = 3, rangeStart: string = '', rangeEnd: string = ''): string {
  const svc = ScheduleService.getInstance();
  const payload = new SharePayload();
  payload.rules = svc.getRules();
  if (mode === 4) {
    payload.days = [];
  } else if (mode === 5 && rangeStart !== '' && rangeEnd !== '') {
    const start = rangeStart <= rangeEnd ? rangeStart : rangeEnd;
    const end = rangeStart <= rangeEnd ? rangeEnd : rangeStart;
    payload.days = svc.getDays().filter((d: DayEntry) => d.date >= start && d.date <= end);
  } else {
    payload.days = filterDaysByMode(svc.getDays(), mode);
  }
  return JSON.stringify(payload);
}
