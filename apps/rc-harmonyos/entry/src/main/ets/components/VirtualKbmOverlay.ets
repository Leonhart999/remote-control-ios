import * as core from 'libentry.so';
import { DEFAULT_KBM_PROFILES, HapticLevel } from '../Remote';
import { triggerHaptic } from '../Services';
import {
  KbmBox, KbmControl, KbmProfile, KbmSector, addControl, bindingKeys, controlLabel, fromTemplate,
  hitControl, kbmBox, kbmScan, moveControl, newControl, withControls,
} from '../KbmLayout';
import { KbmInput, KbmWheel, gyroActive } from '../KbmInput';
import { InputWindow } from '../InputWindow';
import { KbmDevice, KbmStore } from '../KbmDevice';
import { KbmEditorPanel } from './KbmEditorPanel';

@Component
struct KbmControlBadge {
  @Prop control: KbmControl = newControl('', 'key');
  @Prop boxCx: number = 0;
  @Prop boxCy: number = 0;
  @Prop boxSize: number = 44;
  @Prop isPressed: boolean = false;
  @Prop isSelected: boolean = false;
  @Prop isEn: boolean = false;

  build() {
    Text(controlLabel(this.control) + (this.control.triggerMode === 'turbo' ? `\n${this.control.turboRateHz} Hz` :
      this.control.triggerMode === 'toggle' ? (this.isEn ? '\nLock' : '\n锁定') : ''))
      .width(this.boxSize).height(this.boxSize).fontSize(13).fontWeight(FontWeight.Bold)
      .minFontSize(8).maxFontSize(13).maxLines(3).textAlign(TextAlign.Center)
      .fontColor(this.isPressed ? '#101720' : '#F5F5F7')
      .backgroundColor(this.isPressed ? '#E691D2FF' :
        this.isSelected ? '#CB245A88' : '#86181A24')
      .borderRadius(this.boxSize / 2)
      .border({ width: this.isSelected ? 2 : 1, color: this.isSelected ? '#91D2FF' : '#80FFFFFF' })
      .position({ x: this.boxCx - this.boxSize / 2, y: this.boxCy - this.boxSize / 2 })
      .zIndex(this.isSelected ? 1 : 0).hitTestBehavior(HitTestMode.None)
  }
}

@Component
struct KbmWheelSectorBadge {
  @Prop label: string = '—';
  @Prop posX: number = 0;
  @Prop posY: number = 0;
  @Prop active: boolean = false;

  build() {
    Text(this.label)
      .width(58).height(34).fontSize(11).textAlign(TextAlign.Center).fontColor('#FFFFFF')
      .backgroundColor(this.active ? '#2167B3' : '#EF171C28').borderRadius(12)
      .position({ x: this.posX, y: this.posY })
      .zIndex(2).hitTestBehavior(HitTestMode.None)
  }
}

@Component
export struct VirtualKbmOverlay {
  @Prop isEn: boolean = false;
  @Prop @Watch('onActiveChange') active: boolean = true;
  onClose: () => void = () => {};

  @State private profile: KbmProfile = fromTemplate(DEFAULT_KBM_PROFILES[0]);
  @State private index: number = 0;
  @State private custom: KbmProfile | null = null;
  @State private editing: boolean = false;
  @State private editPortrait: boolean = false;
  @State private selected: string = '';
  @State private panel: string = '';
  @State private saving: boolean = false;
  @State private areaW: number = 1;
  @State private areaH: number = 1;
  @State private pressed: string[] = [];
  @State private wheel: KbmWheel | null = null;
  @State private gyroAvailable: boolean = false;
  @State private focused: boolean = false;
  private disposed: boolean = false;
  private dragId: number = -1;
  private offsetX: number = 0;
  private offsetY: number = 0;
  private dragging: boolean = false;
  private store: KbmStore | null = null;
  private inputWindow: InputWindow = new InputWindow();
  private device: KbmDevice = new KbmDevice((dx: number, dy: number) => {
    if (this.live()) core.mouseDelta(dx, dy);
  });
  private input: KbmInput = new KbmInput({
    scan: kbmScan,
    key: core.key,
    button: core.button,
    wheel: core.wheel,
    delta: core.mouseDelta,
    later: (callback: () => void, ms: number) => setTimeout(callback, ms),
    cancel: (timer: number) => { clearTimeout(timer); },
  });

  aboutToAppear(): void {
    const context = this.getUIContext().getHostContext();
    if (!context) return;
    try {
      this.store = new KbmStore(context);
      this.custom = this.store.custom();
      const saved = this.store.selected();
      this.index = saved === 2 && !this.custom ? 0 : saved;
      this.profile = this.savedProfile();
    } catch {
      this.notify(this.isEn ? 'Could not load layout' : '无法读取布局');
    }
    this.device.open();
    this.gyroAvailable = this.device.available;
    this.inputWindow.watch(this.getUIContext().getWindowName(), (focused: boolean) => {
      this.focused = focused;
      this.onActiveChange();
    });
    this.focused = this.inputWindow.active;
    this.syncGyro();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.inputWindow.close();
    this.device.close();
    this.input.release();
    core.release();
  }

  private notify(message: string): void {
    if (this.disposed) return;
    try {
      this.getUIContext().getPromptAction().showToast({ message });
    } catch {
    }
  }

  private live(): boolean {
    return !this.disposed && this.active && this.focused && !this.editing && !this.panel;
  }

  private onActiveChange(): void {
    if (!this.live()) this.releaseInput();
    else this.syncGyro();
  }

  private syncGyro(): void {
    this.device.sync(gyroActive(this.profile.gyroMode, this.live(), this.input.aiming()), this.profile.gyroSensitivity);
    this.gyroAvailable = this.device.available;
  }

  private releaseInput(): void {
    this.dragId = -1;
    this.device.stop();
    this.input.release();
    this.pressed = [];
    this.wheel = null;
    core.release();
  }

  private savedProfile(): KbmProfile {
    if (this.index === 2 && this.custom) return this.custom;
    return fromTemplate(DEFAULT_KBM_PROFILES[this.index === 1 ? 1 : 0]);
  }

  private select(index: number): void {
    if (index === this.index || this.editing) return;
    this.releaseInput();
    this.index = index;
    this.profile = this.savedProfile();
    this.syncGyro();
    this.store?.select(index).catch(() => {
      this.notify(this.isEn ? 'Could not remember profile' : '无法记住所选布局');
    });
  }

  private edit(): void {
    this.releaseInput();
    this.editPortrait = this.areaW < this.areaH;
    this.editing = true;
    this.selected = '';
    this.notify(this.isEn ? 'Drag to move, tap to edit or delete.' : '拖动调整位置，点按修改绑定或删除。');
  }

  private finishEdit(): void {
    this.dragId = -1;
    this.selected = '';
    this.profile = this.savedProfile();
    this.editing = false;
    this.syncGyro();
  }

  private async save(): Promise<void> {
    if (this.saving) return;
    this.dragId = -1;
    this.saving = true;
    try {
      if (!this.store) throw new Error('Preferences unavailable');
      await this.store.save(this.profile);
      if (this.disposed) return;
      this.custom = this.profile;
      this.index = 2;
      this.finishEdit();
    } catch {
      this.notify(this.isEn ? 'Could not save. Check layout size and storage.' : '保存失败，请检查布局大小和存储空间。');
    } finally {
      if (!this.disposed) this.saving = false;
    }
  }

  private controls(): KbmControl[] {
    return (this.editing ? this.editPortrait : this.areaW < this.areaH) ?
      this.profile.layouts.portrait : this.profile.layouts.landscape;
  }

  private selection(): KbmControl {
    return this.controls().find((c: KbmControl) => c.id === this.selected) || newControl('', 'key');
  }

  private replace(control: KbmControl | null): void {
    const items = this.controls().slice();
    const i = items.findIndex((c: KbmControl) => c.id === this.selected);
    if (i < 0) return;
    if (control) items[i] = control;
    else {
      items.splice(i, 1);
      this.selected = '';
    }
    this.profile = withControls(this.profile, this.editPortrait, items);
  }

  private insert(type: string): void {
    const item = addControl(this.controls(), type);
    if (item) {
      this.profile = withControls(this.profile, this.editPortrait, this.controls().concat(item));
      this.selected = item.id;
    } else this.notify(this.isEn ? 'Up to 24 controls per layout' : '每个方向最多 24 个控件');
    this.panel = '';
  }

  private box(c: KbmControl): KbmBox {
    return kbmBox(c, this.areaW, this.areaH);
  }

  private editTouch(type: TouchType, p: TouchObject): void {
    if (type === TouchType.Down && this.dragId < 0) {
      const hit = hitControl(this.controls(), p.x, p.y, this.areaW, this.areaH, this.selected);
      this.selected = hit ? hit.id : '';
      if (!hit) return;
      this.dragId = p.id;
      this.dragging = false;
      const box = this.box(hit);
      this.offsetX = box.cx - p.x;
      this.offsetY = box.cy - p.y;
    } else if (this.dragId === p.id) {
      const c = this.selection();
      const x = p.x + this.offsetX;
      const y = p.y + this.offsetY;
      const b = this.box(c);
      if (this.dragging || Math.hypot(x - b.cx, y - b.cy) > 4) {
        this.dragging = true;
        this.replace(moveControl(c, x, y, this.areaW, this.areaH));
      }
      if (type === TouchType.Up) {
        this.dragId = -1;
        if (!this.dragging) this.panel = 'bind';
      }
    }
  }

  private touch(event: TouchEvent): void {
    event.stopPropagation();
    if (event.type === TouchType.Cancel || (event.type === TouchType.Up && !event.changedTouches.length)) {
      this.releaseInput();
      this.syncGyro();
      return;
    }
    if (this.panel || this.saving || (!this.editing && !this.live())) return;
    const wasAiming = !this.editing && this.input.aiming();
    for (const p of event.changedTouches) {
      if (this.editing) this.editTouch(event.type, p);
      else if (event.type === TouchType.Down) {
        const c = hitControl(this.controls(), p.x, p.y, this.areaW, this.areaH, '');
        this.input.down(p.id, p.x, p.y, c, c ? this.box(c) : null, this.profile);
        if (c) triggerHaptic(c.haptic as HapticLevel, c.type === 'fire_aim');
      } else if (event.type === TouchType.Move) this.input.move(p.id, p.x, p.y, this.profile);
      else if (event.type === TouchType.Up) this.input.finish(p.id, false);
    }
    if (this.editing) return;
    if (this.wheel !== this.input.wheel) this.wheel = this.input.wheel;
    if (event.type !== TouchType.Move) {
      this.pressed = this.input.pressed();
      this.syncGyro();
    } else if (this.input.aiming() !== wasAiming) {
      this.syncGyro();
    }
  }

  private resize(area: Area): void {
    const w = Math.max(1, Number(area.width));
    const h = Math.max(1, Number(area.height));
    if (this.areaW === w && this.areaH === h) return;
    this.releaseInput();
    this.areaW = w;
    this.areaH = h;
    if (!this.editing) this.syncGyro();
  }

  @Builder
  private chip(label: () => string, on: () => boolean, action: () => void) {
    Button(label()).height(32).fontSize(12).fontColor(on() ? '#101720' : '#F5F5F7')
      .backgroundColor(on() ? '#91D2FF' : '#D4252936').padding({ left: 10, right: 10 })
      .onClick(() => { this.dragId = -1; action(); })
  }

  @Builder
  private kbmToolbar() {
    Row({ space: 5 }) {
      Scroll() {
        Row({ space: 5 }) {
          if (this.editing) {
            this.chip(() => this.isEn ? '+ Add' : '+ 添加', () => false, () => { this.panel = 'add'; })
            if (this.selected) {
              this.chip(() => (this.isEn ? 'Edit ' : '编辑 ') + controlLabel(this.selection()), () => true,
                () => { this.panel = 'bind'; })
            }
            this.chip(() => this.editPortrait ? (this.isEn ? 'Portrait' : '竖屏') : (this.isEn ? 'Landscape' : '横屏'),
              () => false, () => { this.editPortrait = !this.editPortrait; this.selected = ''; })
            this.chip(() => this.isEn ? 'Gyro / aim' : '陀螺仪 / 瞄准', () => this.profile.gyroMode !== 'off', () => {
              this.panel = 'settings';
            })
            this.chip(() => this.isEn ? 'Import' : '导入', () => false, () => { this.panel = 'import'; })
            this.chip(() => this.isEn ? 'Export' : '导出', () => false, () => { this.panel = 'export'; })
          } else {
            this.chip(() => this.isEn ? 'FPS' : 'FPS 射击', () => this.index === 0, () => { this.select(0); })
            this.chip(() => this.isEn ? 'MOBA / RPG' : 'MOBA / 动作', () => this.index === 1, () => { this.select(1); })
            if (this.custom) {
              this.chip(() => this.isEn ? 'Custom' : '自定义', () => this.index === 2, () => { this.select(2); })
            }
            if (this.profile.gyroMode !== 'off') {
              Text(this.gyroAvailable ? (this.isEn ? 'Gyro' : '陀螺仪') : (this.isEn ? 'No gyro' : '陀螺仪不可用'))
                .fontColor(this.gyroAvailable ? '#91D2FF' : '#FFCD89').fontSize(12)
            }
            if (!this.active || !this.focused) {
              Text(this.isEn ? 'Paused' : '已暂停').fontColor('#FFCD89').fontSize(12)
            }
          }
        }
      }.scrollable(ScrollDirection.Horizontal).scrollBar(BarState.Auto).align(Alignment.Start).layoutWeight(1)
      if (this.editing) {
        this.chip(() => this.isEn ? 'Cancel' : '取消', () => false, () => { this.finishEdit(); })
        this.chip(() => this.index !== 2 && this.custom ? (this.isEn ? 'Replace custom' : '覆盖自定义') :
          (this.isEn ? 'Save' : '保存'), () => true, () => { this.save(); })
      } else {
        this.chip(() => this.isEn ? 'Edit' : '编辑', () => false, () => { this.edit(); })
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.xmark')).fontSize(12).fontColor(['#F5F5F7'])
        }.width(32).height(32).backgroundColor('#BADE3834')
        .accessibilityText(this.isEn ? 'Close virtual keyboard and mouse' : '关闭虚拟键鼠')
        .onClick(() => { this.releaseInput(); this.onClose(); })
      }
    }
    .enabled(!this.saving).width('100%').height(44).padding({ left: 8, right: 8 })
    .backgroundColor(this.editing ? '#DA111622' : '#66000000')
  }

  @Builder
  private wheelView(wheel: KbmWheel) {
    ForEach(wheel.control.sectors, (s: KbmSector) => {
      KbmWheelSectorBadge({
        label: bindingKeys(s.binding).join('+') || '—',
        posX: Math.max(0, Math.min(this.areaW - 58, wheel.x + 65 * Math.sin(s.index * Math.PI / 3) - 29)),
        posY: Math.max(0, Math.min(this.areaH - 34, wheel.y - 65 * Math.cos(s.index * Math.PI / 3) - 17)),
        active: this.wheel?.index === s.index,
      })
    }, (s: KbmSector) => `${wheel.control.id}:${s.index}`)
  }

  @Builder
  private canvas() {
    Stack({ alignContent: Alignment.TopStart }) {
      ForEach(this.controls(), (c: KbmControl) => {
        KbmControlBadge({
          control: c,
          boxCx: this.box(c).cx,
          boxCy: this.box(c).cy,
          boxSize: this.box(c).size,
          isPressed: this.pressed.includes(c.id),
          isSelected: this.selected === c.id,
          isEn: this.isEn,
        })
      }, (c: KbmControl) => c.id)
      if (this.wheel) {
        this.wheelView(this.wheel)
      }
    }
    .id('kbm-canvas').width('100%').layoutWeight(1).clip(true)
    .backgroundColor(this.editing ? '#55000000' : '#00000000')
    .opacity(this.editing ? 1 : this.profile.opacity)
    .onAreaChange((_old: Area, area: Area) => { this.resize(area); })
    .onTouch((e: TouchEvent) => { this.touch(e); })
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      Column() {
        this.kbmToolbar()
        this.canvas()
      }.width('100%').height('100%')
      if (this.panel) {
        Stack({ alignContent: Alignment.Center }) {
          KbmEditorPanel({
            mode: this.panel, isEn: this.isEn, available: this.gyroAvailable,
            profile: this.profile, control: this.selection(),
            onDismiss: () => { this.panel = ''; },
            onControl: (next: KbmControl | null) => { this.replace(next); this.panel = ''; },
            onAdd: (type: string) => { this.insert(type); },
            onProfile: (next: KbmProfile) => {
              if (this.panel === 'import') {
                this.selected = '';
                this.notify(this.isEn ? 'Preview only. Save to replace Custom.' : '仅预览，保存后将覆盖自定义布局。');
              }
              this.profile = next;
              this.panel = '';
            },
          })
        }.width('100%').height('100%').backgroundColor('#99000000')
        .onTouch((event: TouchEvent) => { event.stopPropagation(); })
      }
    }.width('100%').height('100%')
  }
}
