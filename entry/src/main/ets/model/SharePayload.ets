// 碰一碰/华为分享传输的数据包：排版规则 + 排班数据（以 JSON 文本负载经 Share Kit 传输）
import { DayEntry, ShiftRules } from './ScheduleTypes';
import { ScheduleService } from '../service/ScheduleService';

// 与对端约定的数据包标识
export const PAYLOAD_APP_ID = 'paiban';

export class SharePayload {
  app: string = PAYLOAD_APP_ID;
  ver: number = 1;
  rules: ShiftRules | null = null; // 排版规则（可能为空）
  days: DayEntry[] = [];           // 排班数据（可能为空数组）
}

// 用当前本地数据构造数据包 JSON（文本负载，总量需 ≤200KB，Share Kit IPC 上限）
export function buildPayloadJson(): string {
  const svc = ScheduleService.getInstance();
  const payload = new SharePayload();
  payload.rules = svc.getRules();
  payload.days = svc.getDays();
  return JSON.stringify(payload);
}
