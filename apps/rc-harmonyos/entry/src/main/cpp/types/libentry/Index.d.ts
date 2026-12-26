// Unified N-API contract for `libentry.so` (HarmonyOS NEXT native bridge over `rc-mobile-ffi`).
// Event-driven push via napi_threadsafe_function (zero polling, zero C++ JSON building).

export type StatePatchCallback = (domainId: number, json: string) => void;
export type BinaryEventCallback = (
  kind: number,
  sessionToken: number,
  metaJson: string,
  data: ArrayBuffer
) => void;
export type CursorPosCallback = (
  sessionToken: number,
  xNorm: number,
  yNorm: number,
  visible: boolean
) => void;
export type SystemKeyCallback = (keyCode: number, down: boolean) => void;

// Control plane
export function init(configJson: string): number;
export function dispatchJson(reqJson: string): string;
export function dispatchJsonAsync(reqJson: string): Promise<string>;
export function disconnect(): void;
export function onForeground(): void;
export function onBackground(): void;

// Event handlers
export function setStatePatchHandler(cb: StatePatchCallback): void;
export function setBinaryHandler(cb: BinaryEventCallback): void;
export function setCursorPosHandler(cb: CursorPosCallback): void;
export function setSystemKeyHandler(cb: SystemKeyCallback): void;
export function onFirstFrame(cb: (sessionToken: number) => void): void;
export function clearEventHandlers(): void;

// Surface binding & media lifecycle
export function attachSurface(surfaceId: string): boolean;
export function detachSurface(surfaceId: string): void;
export function setSurfaceSize(surfaceId: string, width: number, height: number): void;
export function mediaBegin(sessionToken: number): void;
export function mediaEnd(sessionToken: number): void;
export function mediaMarkStreamSwitch(sessionToken: number): void;
export function mediaInvalidatePicture(sessionToken: number): void;

// Zero-JSON hot paths
export function feedTouch(sessionToken: number, words: number[], nowMs: number): number;
export function feedStylus(
  sessionToken: number,
  phase: number,
  x: number,
  y: number,
  pressure: number,
  tiltX: number,
  tiltY: number,
  flags: number,
  nowMs: number
): number;
export function feedMouse(
  sessionToken: number,
  kind: number,
  x: number,
  y: number,
  buttons: number,
  dx: number,
  dy: number,
  nowMs: number
): number;
export function feedKey(sessionToken: number, scan: number, down: boolean): number;
export function feedText(sessionToken: number, text: string): number;
export function feedGamepad(
  sessionToken: number,
  slot: number,
  activeMask: number,
  xinputMask: number,
  lt: number,
  rt: number,
  lx: number,
  ly: number,
  rx: number,
  ry: number
): number;

export function feedGyro(
  sessionToken: number,
  gx: number,
  gy: number,
  gz: number,
  dtSec: number,
  rot: number
): number;
export interface FrameEffects {
  status: number;
  viewportScale: number;
  viewportPanX: number;
  viewportPanY: number;
  hapticsCue: number;
  wantsVsync: boolean;
  nextDeadlineMs: number;
}

export function tickFrame(sessionToken: number, nowMs: number): FrameEffects;
export function imeProbe(sessionToken: number, seq: number, x: number, y: number): number;
export function imeEdit(sessionToken: number, kind: number, generation: number, text: string): number;
export function sendClipboardText(sessionToken: number, text: string, manual: boolean): number;
export function sendClipboardImage(sessionToken: number, png: ArrayBuffer, manual: boolean): number;
export function reportMedia(
  sessionToken: number,
  kind: number,
  ptsOrRate: number,
  w: number,
  h: number
): number;

// HarmonyOS key interception (needs ohos.permission.INTERCEPT_INPUT_EVENT)
export function canInterceptKeys(): boolean;
export function setKeyIntercept(on: boolean): boolean;
