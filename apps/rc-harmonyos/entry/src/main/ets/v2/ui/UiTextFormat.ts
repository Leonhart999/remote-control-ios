import type { MonitorInfo } from '../model/Models';
import { KBM_MAX_CONTROLS, KBM_MAX_SHARE_BYTES, KbmImportErrorCode } from '../input/VirtualKbmModels';
import { MobileUiStrings as Texts } from './MobileUiSpec';

export function resolveEffectiveLang(appLang: string | undefined, systemLang: string | undefined): 'zh' | 'en' {
  if (appLang === 'en') {
    return 'en';
  }
  if (appLang === 'zh') {
    return 'zh';
  }
  if (systemLang !== undefined && systemLang.length > 0) {
    return Texts.prefersChinese(systemLang) ? 'zh' : 'en';
  }
  return 'zh';
}

/** 1-based sequential ordinal among virtual displays in the current monitor list (matching Windows viewer). */
export function virtualMonitorOrdinal(monitors: readonly MonitorInfo[], pos: number): number {
  if (pos < 0 || pos >= monitors.length || !monitors[pos].isVirtual) {
    return 0;
  }
  let count = 0;
  for (let i = 0; i <= pos; i++) {
    if (monitors[i].isVirtual) {
      count++;
    }
  }
  return count;
}

/** 1-based sequential ordinal among physical (non-virtual) displays in the current monitor list. */
export function physicalMonitorOrdinal(monitors: readonly MonitorInfo[], pos: number): number {
  if (pos < 0 || pos >= monitors.length || monitors[pos].isVirtual) {
    return 0;
  }
  let count = 0;
  for (let i = 0; i <= pos; i++) {
    if (!monitors[i].isVirtual) {
      count++;
    }
  }
  return count;
}

export function localizeNativeMessage(zh: boolean, raw: string): string {
  if (zh) {
    return raw;
  }
  if (raw === '连接码已识别，正在与对方握手…') {
    return 'Connection code recognized, handshaking...';
  }
  if (raw === '连接码已识别。中转未响应，正在尝试直连电脑…') {
    return 'Relay unreachable; trying direct connection...';
  }
  if (raw === '连接码已识别，但中转未响应，也没有可用的直连地址。请让两台设备连同一 Wi-Fi，或检查中转网络后重试。') {
    return 'Relay unreachable and no direct address available. Connect both devices to the same Wi-Fi or check the relay network.';
  }
  if (raw.startsWith('中转未接受该连接码') || raw.startsWith('中转未找到有效邀请')) {
    return 'Relay rejected the connection code (used, expired, or device removed from relay). Confirm the PC is still on this relay and generate a new code.';
  }
  const relayHandshakePrefix: string = '连接码已识别，但中转握手失败：';
  if (raw.startsWith(relayHandshakePrefix)) {
    return `Connection code recognized, but relay handshake failed: ${raw.slice(relayHandshakePrefix.length)}`;
  }
  if (raw === '对方已把这台设备从设备列表中删除') {
    return 'The computer removed this device from its list';
  }
  if (raw === '连接码已过期（超过 1 小时），请在对方重新复制') {
    return 'Connection code expired (> 1 hour). Copy a new one on the PC.';
  }
  if (raw === '连接码已被其他设备使用，请在对方重新复制') {
    return 'Connection code was already used. Copy a new one on the PC.';
  }
  if (raw === '连接码无效或对方软件已重启，请重新复制') {
    return 'Connection code is invalid or the computer restarted. Copy a new one.';
  }
  return raw;
}

export function monitorTitle(zh: boolean,
  index: number,
  primary: boolean,
  isVirtual: boolean,
  virtualOrdinal: number,
  physicalOrdinal: number = 0,
): string {
  if (isVirtual) {
    return virtualOrdinal > 0 ? `${Texts.displayMonVirtual(zh)} ${virtualOrdinal}` : `${Texts.displayMonVirtual(zh)} ${index + 1}`;
  }
  const num: number = physicalOrdinal > 0 ? physicalOrdinal : index + 1;
  if (primary) {
    return `${Texts.displayMonPrimary(zh)} ${num}`;
  }
  return `${Texts.displayMonScreen(zh)} ${num}`;
}

export function monitorTitleAt(zh: boolean, monitors: readonly MonitorInfo[], position: number): string {
  if (position < 0 || position >= monitors.length) {
    return '';
  }
  const cur: MonitorInfo = monitors[position];
  return monitorTitle(zh,
    cur.index,
    cur.primary,
    cur.isVirtual,
    virtualMonitorOrdinal(monitors, position),
    physicalMonitorOrdinal(monitors, position),
  );
}

export function monitorKind(zh: boolean, kind: number): string {
  switch (kind) {
    case 1:
      return Texts.displayMonKindPersistent(zh);
    case 2:
      return Texts.displayMonKindTemp(zh);
    case 3:
      return Texts.displayMonKindAuto(zh);
    default:
      return '';
  }
}

export function fileTargetUnavailable(zh: boolean, status: string): string {
  return status === 'offline' ? Texts.filesFileTargetOffline(zh) : Texts.filesFileTargetNotConnected(zh);
}

export function fileTransferError(zh: boolean, reason: string | null): string {
  if (reason === null || reason.trim().length === 0) {
    return Texts.filesFileFailed(zh);
  }
  return Texts.filesTransferError(zh, Texts.filesFileFailed(zh), reason);
}

export function unlockResultError(zh: boolean, reasonCode: number): string {
  switch (reasonCode) {
    case 2:
      return Texts.securityUnlockErrorUnsupported(zh);
    case 3:
      return Texts.securityUnlockErrorRateLimited(zh);
    case 4:
      return Texts.securityUnlockErrorTimedOut(zh);
    case 5:
      return Texts.securityUnlockErrorCheckCredential(zh);
    default:
      return Texts.securityUnlockErrorFailed(zh);
  }
}

export function kbmShareError(zh: boolean, code: KbmImportErrorCode | null): string {
  switch (code) {
    case KbmImportErrorCode.TOO_LARGE:
      return Texts.kbmShareErrorTooLarge(zh, String(Math.floor(KBM_MAX_SHARE_BYTES / 1024)));
    case KbmImportErrorCode.INVALID_JSON:
      return Texts.kbmShareErrorInvalidJson(zh);
    case KbmImportErrorCode.UNSUPPORTED_VERSION:
      return Texts.kbmShareErrorUnsupportedVersion(zh);
    case KbmImportErrorCode.INVALID_SCHEMA:
      return Texts.kbmShareErrorInvalidSchema(zh);
    case KbmImportErrorCode.TOO_MANY_CONTROLS:
      return Texts.kbmShareErrorTooManyControls(zh, String(KBM_MAX_CONTROLS));
    case KbmImportErrorCode.INVALID_KEY_BINDING:
      return Texts.kbmShareErrorInvalidKeyBinding(zh);
    case KbmImportErrorCode.INVALID_NUMBER:
      return Texts.kbmShareErrorInvalidNumber(zh);
    case null:
    default:
      return Texts.kbmShareErrorCopyFailed(zh);
  }
}
