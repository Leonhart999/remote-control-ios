import { MobileUiStrings as Texts } from './MobileUiSpec';
import { localizeNativeMessage, fileTargetUnavailable } from './UiTextFormat';
import { common, Want } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { DeviceItem } from '../model/Models';
import { rcAppStore, RcAppStore } from '../state/RcAppStore';
import { windowEnv, WindowEnvStore } from '../state/WindowEnvStore';
import { ReleaseNotesPayload } from '../update/ReleaseNotesStore';
import {
  AmbientWallpaperBackground,
  DeviceFormIcon,
  GearIcon,
  HairlineDivider,
  LiquidGlassGroup,
  LiquidGlassSheetContent,
  LiquidNavCircleButton,
  LiquidRowPillButton,
  LiquidSheetButton,
  RcMediaIcons,
  RcSymbols,
  SectionHeader,
  StatusDot,
} from './DesignSystem';
import {
  FilePendingRows,
  FileShareTarget,
  ReceivedFileItem,
  ReceivedTextItem,
  SendTextDialog,
  TextPreviewSheet,
} from './FileActions';
import { createGlassBackdrop, GlassBackdrop, GlassRimStroke, scaleGlassBlurRadius } from './GlassBackdrop';
import { MotionParams, MotionTransitions, SCALE_PRESS_BUTTON, SCALE_PRESS_PILL } from './Motion';
import { ControlCenterGuidePage, OnboardingStore } from './OnboardingGuide';
import { QrScannerScreen } from './QrScannerScreen';
import { ReleaseNotesOverlay } from './ReleaseNotesOverlay';
import {
  DARK_GLASS_RIM_STOPS,
  getRcPalette,
  LIGHT_GLASS_RIM_STOPS,
  RcPalette,
  RcRadii,
} from './Theme';

const NOOP_OPEN_LINK: (item: ReceivedTextItem) => void = (_item: ReceivedTextItem): void => {};
const SYMBOL_EDIT: Resource = $r('sys.symbol.square_and_pencil');
const SYMBOL_TRASH: Resource = $r('sys.symbol.trash');

function isComputerForm(form: string): boolean {
  const lower = form.toLowerCase();
  return lower !== 'phone' && lower !== 'tablet';
}

function chunkDevices(list: ReadonlyArray<DeviceItem>): Array<Array<DeviceItem>> {
  const rows: Array<Array<DeviceItem>> = [];
  for (let i = 0; i < list.length; i += 2) {
    if (i + 1 < list.length) {
      rows.push([list[i], list[i + 1]]);
    } else {
      rows.push([list[i]]);
    }
  }
  return rows;
}

function resolveStatusDotColor(device: DeviceItem, p: RcPalette): string | null {
  if (device.ask === 'in' || device.ask === 'out') {
    return p.warn;
  }
  if (device.status === 'checking') {
    return p.warn;
  }
  if (device.isOnline && device.path === 'public') {
    return p.warn;
  }
  if (device.isOnline) {
    return p.green;
  }
  if (device.status === 'unreachable' || device.status === 'refused') {
    return p.red;
  }
  return null;
}

function resolveStatusDotBreathing(device: DeviceItem): boolean {
  return device.ask === 'in' ||
    device.ask === 'out' ||
    device.status === 'checking' ||
    (device.isOnline && device.path === 'public');
}

function resolveStatusTextColor(device: DeviceItem, p: RcPalette): string {
  if (device.ask === 'in') {
    return p.warnText;
  }
  if (device.status === 'unreachable' || device.status === 'refused') {
    return p.redText;
  }
  return p.label2;
}

function resolveStatusText(device: DeviceItem, zh: boolean): string {
  if (device.ask === 'in') {
    return Texts.devicesRememberAsking(zh);
  }
  if (device.ask === 'out') {
    return Texts.devicesRememberSent(zh);
  }
  if (device.status === 'checking') {
    return Texts.devicesStatusChecking(zh);
  }
  if (device.status === 'unreachable') {
    return Texts.devicesStatusUnreachable(zh);
  }
  if (device.status === 'refused') {
    return device.error.length > 0 ? localizeNativeMessage(zh, device.error) : Texts.devicesStatusRefused(zh);
  }
  if (device.status === 'offline') {
    return Texts.devicesStatusOffline(zh);
  }
  if (device.isOnline && device.path === 'public') {
    return Texts.devicesStatusTryingDirect(zh);
  }
  if (device.isOnline) {
    let kind: string = !zh ? 'Online' : '在线';
    if (device.path === 'direct') {
      kind = Texts.devicesStatusDirect(zh);
    } else if (device.path === 'relay') {
      kind = Texts.devicesStatusRelay(zh);
    }
    if (device.rttMs > 0) {
      return `${kind} · ${device.rttMs} ms`;
    }
    return kind;
  }
  return Texts.devicesStatusOffline(zh);
}

const EMPTY_DEVICE: DeviceItem = new DeviceItem({
  id: '',
  shortId: '',
  name: '',
  form: '',
  status: 'offline',
  rttMs: 0,
  path: 'direct',
  onLan: false,
  remembered: false,
  unlockSettings: false,
  hasSelfHostedRelay: false,
  ask: 'none',
  error: '',
});

@ComponentV2
struct DevicesAddButton {
  @Param accessibilityLabel: string = '';
  @Event onAction: () => void = () => {};
  @Event onLongAction: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private pressed: boolean = false;
  private env: WindowEnvStore = windowEnv;

  @Computed
  get palette(): RcPalette {
    return getRcPalette(this.env.isDark);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph(RcSymbols.PLUS)
        .fontSize(19)
        .fontColor([this.palette.label])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        .hitTestBehavior(HitTestMode.None)
    }
    .width(36)
    .height(36)
    .borderRadius(18)
    .clip(true)
    .backgroundColor(this.palette.navBtnBg)
    .border({
      width: 0.85,
      color: this.palette.isDark ? '#29FFFFFF' : '#C7FFFFFF',
      radius: 18,
    })
    .shadow({
      radius: this.palette.isDark ? 10 : 8,
      color: this.palette.isDark ? '#66000000' : '#2619233A',
      offsetX: 0,
      offsetY: 2,
    })
    .scale({
      x: this.pressed ? SCALE_PRESS_BUTTON : 1.0,
      y: this.pressed ? SCALE_PRESS_BUTTON : 1.0,
    })
    .animation(MotionParams.liquidPress(this.pressed))
    .accessibilityText(this.accessibilityLabel)
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .gesture(
      GestureGroup(
        GestureMode.Exclusive,
        LongPressGesture({ repeat: false, duration: 420 })
          .onAction(() => {
            this.pressed = false;
            this.onHaptic();
            this.onLongAction();
          }),
        TapGesture({ count: 1 })
          .onAction(() => {
            this.onHaptic();
            this.onAction();
          }),
      ),
    )
  }
}

@ComponentV2
struct InlineRenameField {
  @Param value: string = '';
  @Param placeholder: string = '';
  @Param fieldId: string = 'rcInlineRenameInput';
  @Event onValueChange: (val: string) => void = () => {};
  @Event onCommit: (val: string) => void = () => {};
  @Event onCancel: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private cancelPressed: boolean = false;
  private controller: TextInputController = new TextInputController();
  private env: WindowEnvStore = windowEnv;
  private hadFocus: boolean = false;
  private committed: boolean = false;
  private selectedOnMount: boolean = false;
  private focusTimer: number = -1;

  @Computed
  get palette(): RcPalette {
    return getRcPalette(this.env.isDark);
  }

  aboutToAppear(): void {
    this.hadFocus = false;
    this.committed = false;
    this.selectedOnMount = false;
    this.focusTimer = setTimeout(() => {
      this.focusTimer = -1;
      try {
        this.getUIContext().getFocusController().requestFocus(this.fieldId);
      } catch {
        // Ignore if unmounted.
      }
    }, 50);
  }

  aboutToDisappear(): void {
    if (this.focusTimer >= 0) {
      clearTimeout(this.focusTimer);
      this.focusTimer = -1;
    }
  }

  private finishCommit(): void {
    if (this.committed) {
      return;
    }
    this.committed = true;
    this.onCommit(this.value);
  }

  build() {
    Row({ space: 4 }) {
      TextInput({
        text: this.value,
        placeholder: this.placeholder,
        controller: this.controller,
      })
        .id(this.fieldId)
        .fontSize(15)
        .fontWeight(600)
        .fontColor(this.palette.label)
        .placeholderColor(this.palette.label3)
        .caretColor(this.palette.accent)
        .backgroundColor(this.palette.bgField)
        .borderRadius(8)
        .border({ width: 1.2, color: this.palette.label3, radius: 8 })
        .height(28)
        .padding({ left: 7, right: 7, top: 0, bottom: 0 })
        .maxLength(64)
        .enterKeyType(EnterKeyType.Done)
        .layoutWeight(1)
        .onFocus(() => {
          this.hadFocus = true;
          if (!this.selectedOnMount) {
            this.selectedOnMount = true;
            try {
              this.controller.setTextSelection(0, this.value.length);
            } catch {
              // Ignore selection timing error.
            }
          }
        })
        .onBlur(() => {
          if (this.hadFocus && !this.committed) {
            this.finishCommit();
          }
        })
        .onChange((val: string) => {
          const cleaned: string = val.replace(/\n/g, '').slice(0, 64);
          this.onValueChange(cleaned);
        })
        .onSubmit(() => {
          this.finishCommit();
          try {
            this.getUIContext().getFocusController().clearFocus();
          } catch {
            // Ignore.
          }
        })

      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(RcSymbols.CLOSE)
          .fontSize(14)
          .fontColor([this.palette.label2])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          .hitTestBehavior(HitTestMode.None)
      }
      .width(26)
      .height(26)
      .borderRadius(13)
      .backgroundColor(this.palette.bgField)
      .accessibilityText(!this.env.isChinese ? 'Cancel rename' : '取消重命名')
      .scale({
        x: this.cancelPressed ? 0.88 : 1.0,
        y: this.cancelPressed ? 0.88 : 1.0,
      })
      .animation(MotionParams.liquidPress(this.cancelPressed))
      .onTouch((event: TouchEvent) => {
        if (event.type === TouchType.Down) {
          this.cancelPressed = true;
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.cancelPressed = false;
        }
      })
      .onClick(() => {
        this.committed = true;
        try {
          this.getUIContext().getFocusController().clearFocus();
        } catch {
          // Ignore.
        }
        this.onHaptic();
        this.onCancel();
      })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }
}

@ComponentV2
struct IconRowPillButton {
  @Param text: string = '';
  @Param symbol: Resource = RcSymbols.REFRESH;
  @Event onAction: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private pressed: boolean = false;
  private env: WindowEnvStore = windowEnv;

  @Computed
  get palette(): RcPalette {
    return getRcPalette(this.env.isDark);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Row({ space: 4 }) {
        SymbolGlyph(this.symbol)
          .fontSize(13.5)
          .fontColor([this.palette.label])
          .renderingStrategy(SymbolRenderingStrategy.SINGLE)
          .hitTestBehavior(HitTestMode.None)
        Text(this.text)
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.label)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .height(32)
      .padding({ left: 10, right: 12 })
      .borderRadius(RcRadii.pill)
      .clip(true)
      .backgroundColor(this.palette.bgField)
      .alignItems(VerticalAlign.Center)
    }
    .height(44)
    .margin({ top: -6, bottom: -6 })
    .scale({
      x: this.pressed ? SCALE_PRESS_PILL : 1.0,
      y: this.pressed ? SCALE_PRESS_PILL : 1.0,
    })
    .animation(MotionParams.liquidPress(this.pressed))
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      this.onHaptic();
      this.onAction();
    })
  }
}

@ComponentV2
struct DeviceRow {
  @Param device: DeviceItem = EMPTY_DEVICE;
  @Param isRenaming: boolean = false;
  @Param renameDraft: string = '';
  @Param showDivider: boolean = false;
  @Event onConnect: (device: DeviceItem) => void = () => {};
  @Event onAgree: (id: string) => void = () => {};
  @Event onRefuse: (id: string) => void = () => {};
  @Event onCancelAsk: (id: string) => void = () => {};
  @Event onRemember: (id: string) => void = () => {};
  @Event onRetry: (id: string) => void = () => {};
  @Event onForget: (id: string) => void = () => {};
  @Event onStartRename: (device: DeviceItem) => void = () => {};
  @Event onSendFiles: (device: DeviceItem) => void = () => {};
  @Event onSendText: (device: DeviceItem) => void = () => {};
  @Event onRenameDraftChange: (val: string) => void = () => {};
  @Event onCommitRename: (id: string, name: string) => void = () => {};
  @Event onCancelRename: () => void = () => {};
  @Event onHaptic: () => void = () => {};

  @Local private morePressed: boolean = false;
  @Local private menuOpen: boolean = false;
  @Local private rowPressed: boolean = false;
  @Local private askPulseHigh: boolean = false;
  @Local private rowHeight: number = 64;
  @Local private popWidth: number = 228;
  @Local private popHeight: number = 0;
  @Local private pressedMenuKey: string = '';
  private env: WindowEnvStore = windowEnv;

  aboutToAppear(): void {
    this.syncAskPulse();
  }

  @Monitor('device.ask')
  onDeviceAskChanged(): void {
    this.syncAskPulse();
  }

  private syncAskPulse(): void {
    if (this.device.ask === 'in') {
      this.askPulseHigh = false;
      try {
        this.getUIContext().animateTo(
          {
            duration: 1450,
            curve: Curve.FastOutSlowIn,
            iterations: -1,
            playMode: PlayMode.Alternate,
          },
          () => {
            this.askPulseHigh = true;
          },
        );
      } catch {
        this.askPulseHigh = true;
      }
    } else {
      this.askPulseHigh = false;
    }
  }

  @Computed
  get palette(): RcPalette {
    return getRcPalette(this.env.isDark);
  }

  @Computed
  get isAskIn(): boolean {
    return this.device.ask === 'in';
  }

  @Computed
  get isOffline(): boolean {
    return this.device.status === 'offline' && !this.isAskIn;
  }

  @Computed
  get isUnreachOrRefused(): boolean {
    return !this.isAskIn && (this.device.status === 'unreachable' || this.device.status === 'refused');
  }

  @Computed
  get canTapRow(): boolean {
    return !this.isRenaming &&
      (this.device.isOnline || this.device.status === 'checking' || this.isUnreachOrRefused || this.isAskIn);
  }

  @Computed
  get statusDotColor(): string | null {
    return resolveStatusDotColor(this.device, this.palette);
  }

  @Computed
  get statusDotBreathing(): boolean {
    return resolveStatusDotBreathing(this.device);
  }

  @Computed
  get canRecheck(): boolean {
    return this.device.status === 'offline' ||
      this.device.status === 'unreachable' ||
      this.device.status === 'refused';
  }

  @Computed
  get canRemove(): boolean {
    return this.device.remembered || this.canRecheck;
  }

  @Computed
  get canRememberInMenu(): boolean {
    return !this.device.remembered && this.device.isOnline && this.device.ask === 'none';
  }

  @Computed
  get canSendContent(): boolean {
    return isComputerForm(this.device.form);
  }

  build() {
    Column() {
      if (this.showDivider) {
        HairlineDivider({ insetStart: 68, insetEnd: 0, darkOverlay: false })
      }

      Stack({ alignContent: Alignment.Start }) {
        if (this.isAskIn) {
          Column()
            .width('100%')
            .height(this.rowHeight)
            .linearGradient({
              angle: 90,
              colors: [
                [this.palette.askGradA, 0.0],
                [this.palette.askGradB, 0.45],
                [this.palette.askGradC, 1.0],
              ],
            })
            .opacity(this.askPulseHigh ? 1.0 : 0.59)
            .hitTestBehavior(HitTestMode.None)
            .focusable(false)

          Column()
            .width(3)
            .height(Math.max(24, this.rowHeight - 20))
            .borderRadius({ topRight: 3, bottomRight: 3 })
            .backgroundColor(this.palette.warn)
            .opacity(this.askPulseHigh ? 0.85 : 0.50)
            .hitTestBehavior(HitTestMode.None)
            .focusable(false)
        }

        Row({ space: 13 }) {
          DeviceFormIcon({
            form: this.device.form,
            offline: this.isOffline,
            asking: this.isAskIn,
            remembered: this.device.remembered,
          })

          Column({ space: 2 }) {
            if (this.isRenaming) {
              InlineRenameField({
                value: this.renameDraft,
                placeholder: this.device.name,
                fieldId: `rcInlineRename_${this.device.id}`,
                onValueChange: (val: string) => {
                  this.onRenameDraftChange(val);
                },
                onCommit: (val: string) => {
                  this.onCommitRename(this.device.id, val);
                },
                onCancel: () => {
                  this.onCancelRename();
                },
                onHaptic: () => this.onHaptic(),
              })
            } else {
              Text(this.device.name)
                .fontSize(15.5)
                .fontWeight(600)
                .fontColor(this.palette.label)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }

            Row({ space: 6 }) {
              if (this.statusDotColor !== null) {
                StatusDot({
                  color: this.statusDotColor,
                  breathing: this.statusDotBreathing,
                  dotSize: 7,
                })
              }
              Text(resolveStatusText(this.device, this.env.isChinese))
                .fontSize(12.5)
                .fontColor(resolveStatusTextColor(this.device, this.palette))
                .maxLines(this.device.status === 'refused' && this.device.error.length > 0 ? 2 : 1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          if (!this.isRenaming) {
            Row({ space: 6 }) {
              if (this.isAskIn) {
                LiquidRowPillButton({
                  text: Texts.devicesRememberDecline(this.env.isChinese),
                  primary: false,
                  onAction: () => this.onRefuse(this.device.id),
                  onHaptic: () => this.onHaptic(),
                })
                LiquidRowPillButton({
                  text: Texts.devicesRememberAccept(this.env.isChinese),
                  primary: true,
                  onAction: () => this.onAgree(this.device.id),
                  onHaptic: () => this.onHaptic(),
                })
              } else if (this.device.ask === 'out') {
                LiquidRowPillButton({
                  text: Texts.commonCancel(this.env.isChinese),
                  primary: false,
                  onAction: () => this.onCancelAsk(this.device.id),
                  onHaptic: () => this.onHaptic(),
                })
              } else if (this.isUnreachOrRefused) {
                IconRowPillButton({
                  text: Texts.commonRetry(this.env.isChinese),
                  symbol: RcSymbols.REFRESH,
                  onAction: () => this.onRetry(this.device.id),
                  onHaptic: () => this.onHaptic(),
                })
                this.buildMoreButton()
              } else {
                if (!this.device.remembered && this.device.isOnline) {
                  LiquidRowPillButton({
                    text: Texts.devicesRememberTrust(this.env.isChinese),
                    primary: false,
                    onAction: () => this.onRemember(this.device.id),
                    onHaptic: () => this.onHaptic(),
                  })
                }
                this.buildMoreButton()
              }
            }
            .alignItems(VerticalAlign.Center)
          }
        }
        .width('100%')
        .constraintSize({ minHeight: 64 })
        .padding({ left: 15, right: 12, top: 10, bottom: 10 })
        .alignItems(VerticalAlign.Center)
        .onAreaChange((_oldArea: Area, newArea: Area) => {
          const h: number = typeof newArea.height === 'number' ? newArea.height : 64;
          if (h > 0 && Math.abs(h - this.rowHeight) > 0.5) {
            this.rowHeight = h;
          }
        })
      }
      .width('100%')
      .opacity(this.isOffline ? 0.66 : 1.0)
      .scale({
        x: this.rowPressed && this.canTapRow ? 0.988 : 1.0,
        y: this.rowPressed && this.canTapRow ? 0.988 : 1.0,
      })
      .animation(MotionParams.liquidPress(this.rowPressed))
      .onTouch((event: TouchEvent) => {
        if (!this.canTapRow) {
          this.rowPressed = false;
          return;
        }
        if (event.type === TouchType.Down) {
          this.rowPressed = true;
        } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
          this.rowPressed = false;
        }
      })
      .onClick(() => {
        if (!this.canTapRow) {
          return;
        }
        this.onHaptic();
        if (this.isAskIn) {
          this.onAgree(this.device.id);
        } else if (this.device.isOnline || this.device.status === 'checking') {
          this.onConnect(this.device);
        } else if (this.isUnreachOrRefused) {
          this.onRetry(this.device.id);
        }
      })
    }
    .width('100%')
  }

  @Builder
  private buildSendTile(key: string, symbol: Resource, label: string, action: () => void): void {
    Column({ space: 4 }) {
      SymbolGlyph(symbol)
        .fontSize(21)
        .fontColor([this.palette.label])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        .hitTestBehavior(HitTestMode.None)
      Text(label)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette.label)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .padding({ top: 9, bottom: 9 })
    .borderRadius(12)
    .backgroundColor(this.palette.bgField)
    .alignItems(HorizontalAlign.Center)
    .justifyContent(FlexAlign.Center)
    .scale({
      x: this.pressedMenuKey === key ? 0.97 : 1.0,
      y: this.pressedMenuKey === key ? 0.97 : 1.0,
    })
    .animation(MotionParams.liquidPress(this.pressedMenuKey === key))
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressedMenuKey = key;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        if (this.pressedMenuKey === key) {
          this.pressedMenuKey = '';
        }
      }
    })
    .onClick(() => {
      this.onHaptic();
      this.menuOpen = false;
      action();
    })
  }

  @Builder
  private buildPopoverMenuItem(
    key: string,
    symbol: Resource,
    label: string,
    destructive: boolean,
    action: () => void,
  ): void {
    Row({ space: 11 }) {
      SymbolGlyph(symbol)
        .fontSize(18)
        .fontColor([destructive ? this.palette.redText : this.palette.label2])
        .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        .hitTestBehavior(HitTestMode.None)
      Text(label)
        .fontSize(14.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(destructive ? this.palette.redText : this.palette.label)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
    }
    .width('100%')
    .height(42)
    .padding({ left: 12, right: 12 })
    .borderRadius(12)
    .backgroundColor(this.pressedMenuKey === key ? this.palette.bgField : '#00000000')
    .alignItems(VerticalAlign.Center)
    .scale({
      x: this.pressedMenuKey === key ? 0.97 : 1.0,
      y: this.pressedMenuKey === key ? 0.97 : 1.0,
    })
    .animation(MotionParams.liquidPress(this.pressedMenuKey === key))
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.pressedMenuKey = key;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        if (this.pressedMenuKey === key) {
          this.pressedMenuKey = '';
        }
      }
    })
    .onClick(() => {
      this.onHaptic();
      this.menuOpen = false;
      action();
    })
  }

  @Builder
  private buildDevicePopover(): void {
    Stack({ alignContent: Alignment.TopStart }) {
      Column() {
        if (this.canSendContent) {
          Row({ space: 6 }) {
            this.buildSendTile('send_file', RcSymbols.FILE, Texts.sessionCcFiles(this.env.isChinese), () => {
              this.onSendFiles(this.device);
            })
            this.buildSendTile('send_text', RcSymbols.CLIPBOARD, Texts.filesTextTile(this.env.isChinese), () => {
              this.onSendText(this.device);
            })
          }
          .width('100%')

          Column() {
            HairlineDivider({ insetStart: 10, insetEnd: 10, darkOverlay: false })
          }
          .width('100%')
          .padding({ top: 4, bottom: 4 })
        }

        this.buildPopoverMenuItem('rename', SYMBOL_EDIT, Texts.devicesActionRename(this.env.isChinese), false, () => {
          this.onStartRename(this.device);
        })

        if (this.canRememberInMenu) {
          this.buildPopoverMenuItem(
            'remember',
            RcSymbols.CHECK,
            !this.env.isChinese ? 'Remember Computer' : '记住这台电脑',
            false,
            () => {
              this.onRemember(this.device.id);
            },
          )
        }

        if (this.device.ask === 'out') {
          this.buildPopoverMenuItem(
            'cancel_ask',
            RcSymbols.CLOSE,
            !this.env.isChinese ? 'Cancel Request' : '取消记住请求',
            false,
            () => {
              this.onCancelAsk(this.device.id);
            },
          )
        }

        if (this.canRecheck) {
          this.buildPopoverMenuItem('recheck', RcSymbols.REFRESH, Texts.devicesActionRecheck(this.env.isChinese), false, () => {
            this.onRetry(this.device.id);
          })
        }

        if (this.canRemove) {
          Column() {
            HairlineDivider({ insetStart: 10, insetEnd: 10, darkOverlay: false })
          }
          .width('100%')
          .padding({ top: 4, bottom: 4 })

          this.buildPopoverMenuItem(
            'forget',
            SYMBOL_TRASH,
            this.device.remembered ? Texts.devicesActionForget(this.env.isChinese) : Texts.devicesActionRemove(this.env.isChinese),
            true,
            () => {
              this.onForget(this.device.id);
            },
          )
        }
      }
      .width(228)
      .padding(6)

      if (this.popWidth > 0 && this.popHeight > 0) {
        GlassRimStroke({
          strokeW: this.popWidth,
          strokeH: this.popHeight,
          cornerRadius: 18,
          strokeWidth: 0.9,
          stops: this.env.isDark ? DARK_GLASS_RIM_STOPS : LIGHT_GLASS_RIM_STOPS,
        })
      }
    }
    .width(228)
    .borderRadius(18)
    .clip(true)
    .linearGradient({
      angle: 180,
      colors: this.env.isDark
        ? [
          ['#F5252730', 0.0],
          ['#F01B1C23', 1.0],
        ]
        : [
          ['#FCFFFFFF', 0.0],
          ['#F7F7F8FC', 1.0],
        ],
    })
    .onAreaChange((_oldArea: Area, newArea: Area) => {
      const w: number = typeof newArea.width === 'number' ? newArea.width : 228;
      const h: number = typeof newArea.height === 'number' ? newArea.height : 0;
      if (w > 0 && h > 0 && (Math.abs(w - this.popWidth) > 0.5 || Math.abs(h - this.popHeight) > 0.5)) {
        this.popWidth = w;
        this.popHeight = h;
      }
    })
  }

  @Builder
  private buildMoreButton(): void {
    Stack({ alignContent: Alignment.Center }) {
      Image(RcMediaIcons.MORE_HORIZ)
        .width(18)
        .height(18)
        .objectFit(ImageFit.Contain)
        .fillColor(this.palette.label2)
        .draggable(false)
    }
    .width(32)
    .height(32)
    .borderRadius(RcRadii.pill)
    .backgroundColor(this.morePressed || this.menuOpen ? this.palette.bgField : '#00000000')
    .responseRegion({ x: -6, y: -6, width: 44, height: 44 })
    .accessibilityText(!this.env.isChinese ? 'Device actions' : '设备操作')
    .scale({
      x: this.morePressed ? SCALE_PRESS_BUTTON : 1.0,
      y: this.morePressed ? SCALE_PRESS_BUTTON : 1.0,
    })
    .animation(MotionParams.liquidPress(this.morePressed))
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.morePressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.morePressed = false;
      }
    })
    .onClick(() => {
      this.onHaptic();
      this.menuOpen = !this.menuOpen;
    })
    .bindPopup(this.menuOpen, {
      builder: this.buildDevicePopover,
      placement: Placement.BottomRight,
      offset: { x: 0, y: 4 },
      enableArrow: false,
      popupColor: '#00000000',
      backgroundBlurStyle: BlurStyle.NONE,
      radius: 18,
      shadow: {
        radius: 20,
        color: this.env.isDark ? '#80000000' : '#2E19243E',
        offsetX: 0,
        offsetY: 8,
      },
      mask: false,
      autoCancel: true,
      onStateChange: (e) => {
        if (!e.isVisible) {
          this.menuOpen = false;
        }
      },
    })
  }
}

@ComponentV2
export struct DevicesScreen {
  @Param releaseNotesPayload: ReleaseNotesPayload | null = null;
  @Param showOnboardingGuide: boolean = false;
  @Param useInternalQrScanner: boolean = true;
  @Param openAddSheetNonce: number = 0;
  @Event onOpenSettings: () => void = () => {};
  @Event onOpenQrScanner: () => void = () => {};
  @Event onRegisterBackHandler: (handler: (() => boolean) | null) => void = () => {};
  @Event onConnectDevice: (device: DeviceItem) => void = (device: DeviceItem) => {
    rcAppStore.connectDevice(device);
  };
  @Event onDismissOnboarding: () => void = () => {};
  @Event onDismissReleaseNotes: () => void = () => {};
  @Event onOpenFile: (file: ReceivedFileItem) => void = () => {};
  @Event onOpenLink: (item: ReceivedTextItem) => void = NOOP_OPEN_LINK;
  @Event onHaptic: () => void = () => {};

  @Local private showAddSheet: boolean = false;
  @Local private showLocalQrScanner: boolean = false;
  @Local private scanHeroPressed: boolean = false;
  @Local private pasteInput: string = '';
  @Local private pasteFocused: boolean = false;
  @Local private renamingId: string | null = null;
  @Local private renameDraft: string = '';
  @Local private refreshing: boolean = false;
  @Local private scrolled: boolean = false;

  private store: RcAppStore = rcAppStore;
  private env: WindowEnvStore = windowEnv;
  private scroller: Scroller = new Scroller();
  private sheetBackdrop: GlassBackdrop = createGlassBackdrop(true, 26, 1.0);
  private pasteAutoDismissTimer: number = -1;
  private refreshTimer: number = -1;

  aboutToAppear(): void {
    this.onRegisterBackHandler((): boolean => this.handleBack());
  }

  aboutToDisappear(): void {
    this.onRegisterBackHandler(null);
    this.clearTimers();
  }

  @Monitor('openAddSheetNonce')
  onOpenAddSheetRequested(): void {
    if (this.openAddSheetNonce > 0) {
      this.openAddSheet();
    }
  }

  private handleBack(): boolean {
    if (this.showLocalQrScanner) {
      this.showLocalQrScanner = false;
      return true;
    }
    if (this.showAddSheet) {
      this.closeAddSheet();
      return true;
    }
    if (this.renamingId !== null) {
      this.renamingId = null;
      return true;
    }
    return false;
  }

  private clearTimers(): void {
    if (this.pasteAutoDismissTimer >= 0) {
      clearTimeout(this.pasteAutoDismissTimer);
      this.pasteAutoDismissTimer = -1;
    }
    if (this.refreshTimer >= 0) {
      clearTimeout(this.refreshTimer);
      this.refreshTimer = -1;
    }
  }

  @Monitor('store.pasteFeedback')
  onPasteFeedbackChanged(): void {
    const fb = this.store.pasteFeedback;
    if (this.pasteAutoDismissTimer >= 0) {
      clearTimeout(this.pasteAutoDismissTimer);
      this.pasteAutoDismissTimer = -1;
    }
    if (fb !== null && fb.ok && this.showAddSheet) {
      this.pasteAutoDismissTimer = setTimeout(() => {
        this.pasteAutoDismissTimer = -1;
        this.closeAddSheet();
      }, 850);
    }
  }

  @Computed
  get palette(): RcPalette {
    return getRcPalette(this.env.isDark);
  }

  @Computed
  get isWide(): boolean {
    return this.env.windowWidthVp >= 600;
  }

  @Computed
  get horizontalPad(): number {
    return this.isWide ? 24 : 16;
  }

  @Computed
  get maxContentWidth(): number {
    return this.isWide ? 960 : 640;
  }

  @Computed
  get activeDevices(): DeviceItem[] {
    const out: DeviceItem[] = [];
    for (let i = 0; i < this.store.devices.length; i++) {
      const d = this.store.devices[i];
      if (d.status !== 'offline' || d.ask === 'in') {
        out.push(d);
      }
    }
    return out;
  }

  @Computed
  get offlineDevices(): DeviceItem[] {
    const out: DeviceItem[] = [];
    for (let i = 0; i < this.store.devices.length; i++) {
      const d = this.store.devices[i];
      if (d.status === 'offline' && d.ask !== 'in') {
        out.push(d);
      }
    }
    return out;
  }

  @Computed
  get activeWideRows(): Array<Array<DeviceItem>> {
    return this.isWide ? chunkDevices(this.activeDevices) : [];
  }

  @Computed
  get offlineWideRows(): Array<Array<DeviceItem>> {
    return this.isWide ? chunkDevices(this.offlineDevices) : [];
  }

  @Computed
  get hasFileDelivery(): boolean {
    return this.store.fileRows.length > 0 ||
      this.store.lastReceivedFile !== null;
  }

  private openAddSheet(): void {
    this.store.clearPasteFeedback();
    this.pasteInput = '';
    this.getUIContext().animateTo(MotionParams.sheet(), () => {
      this.showAddSheet = true;
    });
  }

  private closeAddSheet(): void {
    this.getUIContext().animateTo(MotionParams.sheet(), () => {
      this.showAddSheet = false;
    });
    this.store.clearPasteFeedback();
  }

  private launchQrScanner(): void {
    this.showAddSheet = false;
    this.store.clearPasteFeedback();
    if (this.useInternalQrScanner) {
      this.showLocalQrScanner = true;
    }
    this.onOpenQrScanner();
  }

  private readClipboardToPasteInput(): void {
    try {
      const sysPb = pasteboard.getSystemPasteboard();
      sysPb.getData().then((data: pasteboard.PasteData) => {
        const text = data.getPrimaryText();
        if (text !== undefined && text !== null && text.trim().length > 0) {
          this.pasteInput = text.trim();
        } else {
          this.store.showToast(Texts.devicesPasteEmptyError(this.env.isChinese));
        }
      }).catch(() => {
        this.store.showToast(Texts.devicesPasteEmptyError(this.env.isChinese));
      });
    } catch {
      this.store.showToast(Texts.devicesPasteEmptyError(this.env.isChinese));
    }
  }

  private submitPasteCode(): void {
    const trimmed = this.pasteInput.trim();
    if (trimmed.length === 0) {
      this.store.showToast(Texts.devicesPasteEmptyError(this.env.isChinese));
      return;
    }
    this.store.pasteCode(trimmed);
  }

  private openExternalLink(item: ReceivedTextItem): void {
    if (this.onOpenLink !== NOOP_OPEN_LINK) {
      this.onOpenLink(item);
      return;
    }
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext | undefined;
      if (ctx !== undefined) {
        const want: Want = {
          action: 'ohos.want.action.viewData',
          uri: item.text.trim(),
        };
        ctx.startAbility(want).catch(() => {
          this.store.copyReceivedText(item);
        });
      }
    } catch {
      this.store.copyReceivedText(item);
    }
  }

  private triggerPullRefresh(): void {
    this.refreshing = true;
    this.store.triggerScan();
    if (this.refreshTimer >= 0) {
      clearTimeout(this.refreshTimer);
    }
    this.refreshTimer = setTimeout(() => {
      this.refreshTimer = -1;
      this.refreshing = false;
    }, 900);
  }

  private startRename(device: DeviceItem): void {
    this.renamingId = device.id;
    this.renameDraft = device.name;
  }

  private handleSendFiles(device: DeviceItem): void {
    if (!device.isOnline) {
      this.store.showToast(fileTargetUnavailable(this.env.isChinese, device.status));
      return;
    }
    this.store.pickAndSendFiles(device.id);
  }

  private handleSendText(device: DeviceItem): void {
    if (!device.isOnline) {
      this.store.showToast(fileTargetUnavailable(this.env.isChinese, device.status));
      return;
    }
    this.store.openSendTextDialog(device);
  }

  private commitRename(id: string, nextName: string): void {
    const trimmed: string = nextName.trim();
    let currentName: string = '';
    for (let i = 0; i < this.store.devices.length; i++) {
      if (this.store.devices[i].id === id) {
        currentName = this.store.devices[i].name;
        break;
      }
    }
    this.renamingId = null;
    this.renameDraft = '';
    if (trimmed.length > 0 && trimmed !== currentName) {
      this.store.renameDevice(id, trimmed);
    }
  }

  @Builder
  private buildDeviceRow(device: DeviceItem, showDivider: boolean): void {
    DeviceRow({
      device: device,
      isRenaming: this.renamingId === device.id,
      renameDraft: this.renamingId === device.id ? this.renameDraft : '',
      showDivider: showDivider,
      onConnect: (d: DeviceItem) => this.onConnectDevice(d),
      onAgree: (id: string) => this.store.agreeRemember(id),
      onRefuse: (id: string) => this.store.refuseRemember(id),
      onCancelAsk: (id: string) => this.store.cancelRemember(id),
      onRemember: (id: string) => this.store.rememberDevice(id),
      onRetry: (id: string) => {
        this.store.retryDevice(id);
        this.store.showToast(Texts.toastToastRechecking(this.env.isChinese));
      },
      onForget: (id: string) => this.store.forgetDevice(id),
      onStartRename: (d: DeviceItem) => this.startRename(d),
      onSendFiles: (d: DeviceItem) => this.handleSendFiles(d),
      onSendText: (d: DeviceItem) => this.handleSendText(d),
      onRenameDraftChange: (val: string) => {
        this.renameDraft = val;
      },
      onCommitRename: (id: string, name: string) => {
        this.commitRename(id, name);
      },
      onCancelRename: () => {
        this.renamingId = null;
        this.renameDraft = '';
      },
      onHaptic: () => this.onHaptic(),
    })
  }

  @Builder
  private buildTopBar(): void {
    Column() {
      Row({ space: 8 }) {
        Text('Remote Control')
          .fontSize(21)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette.label)
          .letterSpacing(-0.5)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        Row({ space: 8 }) {
          DevicesAddButton({
            accessibilityLabel: Texts.devicesAddComputerDesc(this.env.isChinese),
            onAction: () => {
              this.openAddSheet();
            },
            onLongAction: () => {
              this.launchQrScanner();
            },
            onHaptic: () => this.onHaptic(),
          })

          LiquidNavCircleButton({
            btnSize: 36,
            accessibilityLabel: Texts.commonSettings(this.env.isChinese),
            onAction: () => {
              this.onOpenSettings();
            },
            onHaptic: () => this.onHaptic(),
          }) {
            GearIcon({
              tint: this.palette.label,
              iconSize: 17.5,
              strokeWidth: 1.65,
            })
          }
        }
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .constraintSize({ maxWidth: this.maxContentWidth })
      .height(56)
      .padding({
        left: (this.isWide ? 24 : 20) + this.env.safeLeft,
        right: (this.isWide ? 24 : 16) + this.env.safeRight,
      })
      .alignItems(VerticalAlign.Center)

      if (this.scrolled) {
        HairlineDivider({ insetStart: 0, insetEnd: 0, darkOverlay: false })
      }
    }
    .width('100%')
    .padding({ top: this.env.safeTop })
    .backgroundColor(this.scrolled ? this.palette.navStuck : '#00000000')
    .animation({ duration: 220, curve: Curve.EaseInOut })
    .backdropBlur(this.scrolled ? Math.max(0, Math.round(scaleGlassBlurRadius(22, this.env.glassBlur))) : 0)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  private buildAddSheet(): void {
    if (this.showAddSheet) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.palette.sheetBackdrop)
        .transition(MotionTransitions.fade(180))
        .onClick(() => {
          this.closeAddSheet();
        })

      Stack({ alignContent: Alignment.Bottom }) {
        Column() {
          LiquidGlassSheetContent({
            title: Texts.devicesAddSheetTitle(this.env.isChinese),
            darkOverlay: false,
            backdrop: this.sheetBackdrop,
            closeAccessibilityText: Texts.commonClose(this.env.isChinese),
            onDismiss: () => {
              this.closeAddSheet();
            },
            onHaptic: () => this.onHaptic(),
          }) {
            // Hero Scan QR card matching Android `.scan-hero`
            Row({ space: 13 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(RcSymbols.QR_SCAN)
                  .fontSize(22)
                  .fontColor(['#FFFFFFFF'])
                  .renderingStrategy(SymbolRenderingStrategy.SINGLE)
                  .hitTestBehavior(HitTestMode.None)
              }
              .width(44)
              .height(44)
              .borderRadius(13)
              .clip(true)
              .linearGradient({
                angle: 135,
                colors: [
                  ['#FF0A84FF', 0.0],
                  ['#FF38BDF8', 1.0],
                ],
              })
              .shadow({
                radius: 12,
                color: '#850A84FF',
                offsetX: 0,
                offsetY: 3,
              })

              Column({ space: 2 }) {
                Text(Texts.devicesScanHeroTitle(this.env.isChinese))
                  .fontSize(15.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette.label)
                  .letterSpacing(-0.15)
                  .maxLines(1)
                Text(Texts.devicesScanHeroSubtitle(this.env.isChinese))
                  .fontSize(12)
                  .fontColor(this.palette.label2)
                  .lineHeight(16)
                  .maxLines(2)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              SymbolGlyph(RcSymbols.CHEVRON_RIGHT)
                .fontSize(18)
                .fontColor([this.palette.label3])
                .renderingStrategy(SymbolRenderingStrategy.SINGLE)
                .hitTestBehavior(HitTestMode.None)
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 13, bottom: 13 })
            .borderRadius(18)
            .clip(true)
            .linearGradient({
              angle: 135,
              colors: this.env.isDark
                ? [
                  ['#380A84FF', 0.0],
                  ['#1C64D2FF', 1.0],
                ]
                : [
                  ['#21007AFF', 0.0],
                  ['#175AC8FA', 1.0],
                ],
            })
            .border({
              width: 1.0,
              color: this.env.isDark ? '#4264B9FF' : '#33007AFF',
              radius: 18,
            })
            .alignItems(VerticalAlign.Center)
            .scale({
              x: this.scanHeroPressed ? 0.975 : 1.0,
              y: this.scanHeroPressed ? 0.975 : 1.0,
            })
            .animation(MotionParams.liquidPress(this.scanHeroPressed))
            .onTouch((event: TouchEvent) => {
              if (event.type === TouchType.Down) {
                this.scanHeroPressed = true;
              } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
                this.scanHeroPressed = false;
              }
            })
            .onClick(() => {
              this.onHaptic();
              this.launchQrScanner();
            })

            // Or paste divider
            Row({ space: 10 }) {
              Column().height(0.5).backgroundColor(this.palette.separator).layoutWeight(1)
              Text(Texts.devicesAddSheetOr(this.env.isChinese))
                .fontSize(12)
                .fontColor(this.palette.label3)
                .maxLines(1)
              Column().height(0.5).backgroundColor(this.palette.separator).layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)
            .padding({ top: 2, bottom: 2 })

            TextInput({
              text: this.pasteInput,
              placeholder: Texts.devicesPastePlaceholder(this.env.isChinese),
            })
              .fontSize(13.5)
              .fontFamily('monospace')
              .fontColor(this.palette.label)
              .placeholderColor(this.palette.label3)
              .caretColor(this.palette.accent)
              .backgroundColor(this.palette.bgField)
              .borderRadius(14)
              .height(46)
              .padding({ left: 14, right: 14 })
              .border({
                width: this.pasteFocused ? 1.5 : 0.8,
                color: this.pasteFocused ? this.palette.accent : this.palette.separator,
                radius: 14,
              })
              .width('100%')
              .onFocus(() => {
                this.pasteFocused = true;
              })
              .onBlur(() => {
                this.pasteFocused = false;
              })
              .onChange((val: string) => {
                this.pasteInput = val;
              })
              .onSubmit(() => {
                this.submitPasteCode();
              })

            if (this.store.pasteFeedback !== null) {
              Row({ space: 8 }) {
                StatusDot({
                  color: this.store.pasteFeedback.ok ? this.palette.green : this.palette.red,
                  breathing: false,
                  dotSize: 7,
                })
                Text(localizeNativeMessage(this.env.isChinese, this.store.pasteFeedback.message))
                  .fontSize(13)
                  .fontColor(this.store.pasteFeedback.ok ? this.palette.greenText : this.palette.redText)
                  .lineHeight(18)
                  .layoutWeight(1)
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 9, bottom: 9 })
              .borderRadius(12)
              .backgroundColor(this.store.pasteFeedback.ok ? this.palette.greenTint : this.palette.redTint)
              .alignItems(VerticalAlign.Center)
            }

            Row({ space: 10 }) {
              Column() {
                PasteButton({
                  icon: PasteIconStyle.LINES,
                  text: PasteDescription.PASTE,
                  buttonType: ButtonType.Normal,
                })
                  .width('100%')
                  .height(46)
                  .borderRadius(RcRadii.button)
                  .backgroundColor(this.palette.bgField)
                  .fontColor(this.palette.label)
                  .iconColor(this.palette.label)
                  .fontSize(15)
                  .iconSize(16)
                  .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                    if (this.store.pasteBusy) {
                      return;
                    }
                    if (result === PasteButtonOnClickResult.SUCCESS) {
                      this.onHaptic();
                      this.readClipboardToPasteInput();
                    } else {
                      this.store.showToast(Texts.devicesPasteEmptyError(this.env.isChinese));
                    }
                  })
              }
              .layoutWeight(1)

              Column() {
                LiquidSheetButton({
                  text: Texts.devicesBtnAdd(this.env.isChinese),
                  primary: true,
                  isEnabled: this.pasteInput.trim().length > 0,
                  busy: this.store.pasteBusy,
                  onAction: () => {
                    this.submitPasteCode();
                  },
                  onHaptic: () => this.onHaptic(),
                })
              }
              .layoutWeight(1)
            }
            .width('100%')
          }
        }
        .width('100%')
        .padding({
          left: 12 + this.env.safeLeft,
          right: 12 + this.env.safeRight,
          bottom: this.env.safeBottom + 14,
        })
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)
      .transition(MotionTransitions.sheet())
    }
  }

  @Builder
  private buildOnboardingSheet(): void {
    if (this.showOnboardingGuide) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(this.palette.sheetBackdrop)
        .transition(MotionTransitions.fade(180))
        .onClick(() => {
          this.onDismissOnboarding();
        })

      Stack({ alignContent: Alignment.Bottom }) {
        Column() {
          LiquidGlassSheetContent({
            title: !this.env.isChinese ? 'Touch & Control Guide' : '触控与操作指南',
            darkOverlay: false,
            backdrop: this.sheetBackdrop,
            closeAccessibilityText: Texts.commonClose(this.env.isChinese),
            onDismiss: () => {
              this.onDismissOnboarding();
            },
            onHaptic: () => this.onHaptic(),
          }) {
            ControlCenterGuidePage({
              activeMode: this.store.touchMode,
              hostMac: false,
              darkOverlay: false,
              onReplayTutorials: () => {
                const ctx = this.getUIContext().getHostContext() as common.Context | undefined;
                OnboardingStore.resetAll(ctx);
                this.store.showToast(!this.env.isChinese ? 'Tutorials reset' : '已重置新手引导');
              },
              onHaptic: () => this.onHaptic(),
            })
          }
        }
        .width('100%')
        .padding({
          top: this.env.safeTop + 14,
          left: 12 + this.env.safeLeft,
          right: 12 + this.env.safeRight,
          bottom: this.env.safeBottom + 14,
        })
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.Transparent)
      .transition(MotionTransitions.sheet())
    }
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      AmbientWallpaperBackground()

      Refresh({ refreshing: $$this.refreshing }) {
        Scroll(this.scroller) {
          Column({ space: 16 }) {
            if (this.hasFileDelivery) {
              FilePendingRows({
                devices: this.store.devices,
                rows: this.store.fileRows,
                lastReceivedFile: this.store.lastReceivedFile,
                darkOverlay: false,
                onPreviewText: (item: ReceivedTextItem) => {
                  this.store.openTextPreview(item);
                },
                onUseText: (item: ReceivedTextItem, open: boolean) => {
                  if (open) {
                    this.openExternalLink(item);
                  } else {
                    if (this.store.copyReceivedText(item)) {
                      this.store.showToast(Texts.settingsCopiedTick(this.env.isChinese));
                    }
                  }
                },
                onDismissText: (item: ReceivedTextItem) => {
                  this.store.dismissReceivedText(item);
                },
                onCancelTransfer: (jobId: string) => {
                  this.store.cancelFileTransfer(jobId);
                },
                onRetryTransfer: (jobId: string) => {
                  this.store.retryFileTransfer(jobId);
                },
                onDismissTransfer: (jobId: string) => {
                  this.store.dismissFileTransfer(jobId);
                },
                onClearFinishedTransfers: () => {
                  this.store.clearFinishedFileTransfers();
                },
                onOpenFile: (file: ReceivedFileItem) => {
                  this.onOpenFile(file);
                },
                onOpenDir: () => this.store.openReceiveFolder(),
                onDismissLastFile: () => {
                  this.store.dismissLastReceivedFile();
                },
                onHaptic: () => this.onHaptic(),
              })
            }

            if (this.store.initError !== null) {
              LiquidGlassGroup({ cornerRadius: RcRadii.card }) {
                Row({ space: 10 }) {
                  StatusDot({ color: this.palette.red, breathing: false, dotSize: 8 })
                  Text(Texts.devicesInitFailedPrefix(this.env.isChinese) + this.store.initError)
                    .fontSize(13.5)
                    .fontColor(this.palette.redText)
                    .lineHeight(19)
                    .layoutWeight(1)
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 14, bottom: 14 })
                .alignItems(VerticalAlign.Center)
              }
            }

            // Active / Discovered devices section
            if (this.activeDevices.length > 0) {
              Column({ space: 7 }) {
                SectionHeader({
                  title: Texts.devicesDiscoveredSection(this.env.isChinese),
                  trailingText: Texts.devicesDeviceCount(this.env.isChinese, String(this.activeDevices.length)),
                  darkOverlay: false,
                })

                if (this.isWide) {
                  Column({ space: 11 }) {
                    ForEach(
                      this.activeWideRows,
                      (pair: Array<DeviceItem>) => {
                        Row({ space: 11 }) {
                          Column() {
                            LiquidGlassGroup({ muted: false, cornerRadius: 20 }) {
                              this.buildDeviceRow(pair[0], false)
                            }
                          }
                          .layoutWeight(1)

                          if (pair.length > 1) {
                            Column() {
                              LiquidGlassGroup({ muted: false, cornerRadius: 20 }) {
                                this.buildDeviceRow(pair[1], false)
                              }
                            }
                            .layoutWeight(1)
                          } else {
                            Blank().layoutWeight(1)
                          }
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Top)
                      },
                      (pair: Array<DeviceItem>) => `active_row_${pair[0].id}_${pair.length}`,
                    )
                  }
                  .width('100%')
                } else {
                  LiquidGlassGroup({ cornerRadius: RcRadii.card }) {
                    Column() {
                      Repeat<DeviceItem>(this.activeDevices)
                        .each((ri: RepeatItem<DeviceItem>) => {
                          this.buildDeviceRow(ri.item, ri.index > 0)
                        })
                        .key((d: DeviceItem) => d.id)
                    }
                    .width('100%')
                  }
                }
              }
              .width('100%')
            } else if (this.store.devices.length === 0 && this.store.initError === null) {
              Column({ space: 7 }) {
                SectionHeader({
                  title: Texts.devicesDiscoveredSection(this.env.isChinese),
                  trailingText: Texts.devicesDeviceCount(this.env.isChinese, String(0)),
                  darkOverlay: false,
                })

                LiquidGlassGroup({ cornerRadius: RcRadii.card }) {
                  Row({ space: 10 }) {
                    StatusDot({ color: this.palette.label2, breathing: true, dotSize: 7 })
                    Text(Texts.devicesScanningLanEmpty(this.env.isChinese))
                      .fontSize(13.5)
                      .fontColor(this.palette.label2)
                  }
                  .width('100%')
                  .padding({ left: 18, right: 18, top: 24, bottom: 24 })
                  .justifyContent(FlexAlign.Center)
                  .alignItems(VerticalAlign.Center)
                }
              }
              .width('100%')
            }

            // Offline devices section
            if (this.offlineDevices.length > 0) {
              Column({ space: 7 }) {
                SectionHeader({
                  title: Texts.devicesOfflineSection(this.env.isChinese),
                  trailingText: Texts.devicesDeviceCount(this.env.isChinese, String(this.offlineDevices.length)),
                  darkOverlay: false,
                })

                if (this.isWide) {
                  Column({ space: 11 }) {
                    ForEach(
                      this.offlineWideRows,
                      (pair: Array<DeviceItem>) => {
                        Row({ space: 11 }) {
                          Column() {
                            LiquidGlassGroup({ muted: true, cornerRadius: 20 }) {
                              this.buildDeviceRow(pair[0], false)
                            }
                          }
                          .layoutWeight(1)

                          if (pair.length > 1) {
                            Column() {
                              LiquidGlassGroup({ muted: true, cornerRadius: 20 }) {
                                this.buildDeviceRow(pair[1], false)
                              }
                            }
                            .layoutWeight(1)
                          } else {
                            Blank().layoutWeight(1)
                          }
                        }
                        .width('100%')
                        .alignItems(VerticalAlign.Top)
                      },
                      (pair: Array<DeviceItem>) => `offline_row_${pair[0].id}_${pair.length}`,
                    )
                  }
                  .width('100%')
                } else {
                  LiquidGlassGroup({ muted: true, cornerRadius: RcRadii.card }) {
                    Column() {
                      Repeat<DeviceItem>(this.offlineDevices)
                        .each((ri: RepeatItem<DeviceItem>) => {
                          this.buildDeviceRow(ri.item, ri.index > 0)
                        })
                        .key((d: DeviceItem) => d.id)
                    }
                    .width('100%')
                  }
                }
              }
              .width('100%')
            }

            // Footnote
            Text(Texts.devicesHomeFootnote(this.env.isChinese))
              .fontSize(12)
              .fontColor(this.palette.label3)
              .lineHeight(17)
              .textAlign(TextAlign.Center)
              .width('100%')
              .padding({ left: 16, right: 16, top: 4, bottom: 8 })
          }
          .width('100%')
          .constraintSize({ maxWidth: this.maxContentWidth })
          .padding({
            left: this.horizontalPad + this.env.safeLeft,
            right: this.horizontalPad + this.env.safeRight,
            top: this.env.safeTop + 56 + 8,
            bottom: this.env.safeBottom + 28,
          })
          .alignItems(HorizontalAlign.Center)
        }
        .width('100%')
        .height('100%')
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring)
        .align(Alignment.Top)
        .onDidScroll(() => {
          const offset = this.scroller.currentOffset();
          const nextScrolled = offset !== undefined && offset.yOffset > 4;
          if (nextScrolled !== this.scrolled) {
            this.scrolled = nextScrolled;
          }
        })
      }
      .width('100%')
      .height('100%')
      .onRefreshing(() => {
        this.triggerPullRefresh();
      })

      this.buildTopBar()

      // Sheets & Overlays
      this.buildAddSheet()
      this.buildOnboardingSheet()

      SendTextDialog({
        targetName: this.store.sendTextTarget !== null ? this.store.sendTextTarget.name : null,
        darkOverlay: false,
        backdrop: this.sheetBackdrop,
        onSend: (text: string): boolean => {
          const target = this.store.sendTextTarget;
          if (target === null) {
            return false;
          }
          return this.store.sendTextToPeer(target.id, text);
        },
        onDismiss: () => {
          this.store.closeSendTextDialog();
        },
        onHaptic: () => this.onHaptic(),
      })

      TextPreviewSheet({
        item: this.store.previewTextItem,
        devices: this.store.devices,
        darkOverlay: false,
        onCopy: (item: ReceivedTextItem) => {
          if (this.store.copyReceivedText(item)) {
            this.store.showToast(Texts.settingsCopiedTick(this.env.isChinese));
          }
        },
        onOpenLink: (item: ReceivedTextItem) => {
          this.openExternalLink(item);
        },
        onDismiss: () => {
          this.store.closeTextPreview();
        },
        onHaptic: () => this.onHaptic(),
      })

      FileShareTarget({
        shared: this.store.sharedItems,
        devices: this.store.devices,
        localDeviceId: this.store.localDeviceId,
        initError: this.store.initError,
        darkOverlay: false,
        backdrop: this.sheetBackdrop,
        onSendText: (deviceId: string, text: string) => {
          this.store.sendTextToPeer(deviceId, text);
        },
        onSendFiles: (deviceId: string, files: string[]) => {
          this.store.sendFilesToPeer(deviceId, files);
        },
        onTriggerScan: () => {
          this.store.triggerScan();
        },
        onDismiss: () => {
          this.store.clearSharedItems();
        },
        onHaptic: () => this.onHaptic(),
      })

      if (this.showLocalQrScanner) {
        QrScannerScreen({
          open: true,
          onDecodedCode: (code: string) => {
            this.showLocalQrScanner = false;
            this.store.pasteCode(code);
          },
          onSwitchToPaste: () => {
            this.showLocalQrScanner = false;
            this.openAddSheet();
          },
          onClose: () => {
            this.showLocalQrScanner = false;
          },
          onHaptic: () => this.onHaptic(),
        })
      }

      ReleaseNotesOverlay({
        payload: this.releaseNotesPayload,
        darkOverlay: false,
        onDismiss: () => {
          this.onDismissReleaseNotes();
        },
        onHaptic: () => this.onHaptic(),
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette.bg)
  }
}
