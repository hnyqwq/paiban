// 碰一碰/华为分享传输的数据包：排版规则 + 排班数据（整体 JSON，写入沙箱文件后以文件形式分享）
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';
import { DayEntry, ShiftRules } from './ScheduleTypes';
import { ScheduleService } from '../service/ScheduleService';

export const SHARE_PAYLOAD_FILE = 'paiban_share.json';

// 与对端约定的数据包标识
export const PAYLOAD_APP_ID = 'paiban';

export class SharePayload {
  app: string = PAYLOAD_APP_ID;
  ver: number = 1;
  rules: ShiftRules | null = null; // 排版规则（可能为空）
  days: DayEntry[] = [];           // 排班数据（可能为空数组）
}

// 用当前本地数据构造数据包 JSON
export function buildPayloadJson(): string {
  const svc = ScheduleService.getInstance();
  const payload = new SharePayload();
  payload.rules = svc.getRules();
  payload.days = svc.getDays();
  return JSON.stringify(payload);
}

// 把数据包写入沙箱文件，返回文件路径
export function writePayloadFile(context: common.UIAbilityContext): string {
  const path = context.filesDir + '/' + SHARE_PAYLOAD_FILE;
  const file = fileIo.openSync(path, fileIo.OpenMode.CREATE | fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
  fileIo.writeSync(file.fd, buildPayloadJson());
  fileIo.closeSync(file);
  return path;
}

// 写入数据包文件并返回可分享的 file:// URI
export function payloadShareUri(context: common.UIAbilityContext): string {
  return fileUri.getUriFromPath(writePayloadFile(context));
}
