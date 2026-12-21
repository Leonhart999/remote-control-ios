import {
  KBM_CAMERA, KBM_GYRO, KBM_HAPTICS, KBM_KEYS, KBM_MAX_BYTES, KBM_MODES, KBM_MODIFIERS,
  KBM_MOUSE, KBM_TYPES, KbmControl, KbmProfile, KbmSector, bindingKeys, encodeKbm,
  fromTemplate, makeBinding, newControl, parseKbm,
} from '../KbmLayout';
import { DEFAULT_KBM_PROFILES } from '../Remote';
import { readLocalClipboardText, writeLocalClipboardText } from '../Services';

@Component
export struct KbmEditorPanel {
  @Prop isEn: boolean = false;
  @Prop available: boolean = false;
  @Prop profile: KbmProfile = fromTemplate(DEFAULT_KBM_PROFILES[0]);
  @Prop control: KbmControl = newControl('', 'key');
  mode: string = '';
  onDismiss: () => void = () => {};
  onProfile: (profile: KbmProfile) => void = () => {};
  onControl: (control: KbmControl | null) => void = () => {};
  onAdd: (type: string) => void = () => {};

  @State private keys: string[] = [];
  @State private sector: number = 0;
  @State private combo: boolean = false;
  @State private code: string = '';
  @State private message: string = '';
  private disposed: boolean = false;

  aboutToAppear(): void {
    if (this.mode === 'bind') this.readKeys();
    if (this.mode === 'export') this.code = encodeKbm(this.profile);
  }

  aboutToDisappear(): void {
    this.disposed = true;
  }

  private readKeys(): void {
    this.keys = bindingKeys(this.control.type === 'wheel' ? this.control.sectors[this.sector].binding :
      this.control.binding);
    this.combo = this.keys.length > 1;
  }

  private writeKeys(): void {
    const next = makeBinding(this.keys);
    if (this.control.type === 'wheel') this.control.sectors[this.sector].binding = next;
    else if (this.control.type === 'key' || this.control.type === 'fire_aim') this.control.binding = next;
  }

  private pick(id: string): void {
    this.message = '';
    if (!this.combo) {
      this.keys = [id];
      return;
    }
    const ids = this.keys.includes(id) ? this.keys.filter((k: string) => k !== id) : this.keys.concat(id);
    if (ids.length > 0 && !makeBinding(ids)) {
      this.message = this.isEn ? 'Up to 4 keys. Mouse actions can only be combined with modifiers.' :
        '最多 4 键。鼠标动作只能搭配修饰键。';
      return;
    }
    this.keys = bindingKeys(makeBinding(ids));
  }

  private apply(): void {
    if (this.mode === 'bind') {
      this.writeKeys();
      this.onControl(this.control);
    } else if (this.mode === 'import') {
      const imported = parseKbm(this.code);
      if (imported) this.onProfile(imported);
      else this.message = this.isEn ? 'Invalid v2 layout. Check the JSON, bindings and size (32 KiB max).' :
        '布局无效，请检查 v2 JSON、按键绑定和大小（上限 32 KiB）。';
    } else if (this.mode === 'settings') this.onProfile(this.profile);
    else this.onDismiss();
  }

  private async paste(): Promise<void> {
    const text = await readLocalClipboardText();
    if (this.disposed) return;
    if (!text || text.length > KBM_MAX_BYTES) {
      this.message = this.isEn ? 'Clipboard empty, unreadable or over 32 KiB. Paste into the field instead.' :
        '剪贴板为空、不可读或超过 32 KiB。可使用输入框粘贴。';
      return;
    }
    this.message = '';
    this.code = text;
  }

  private async copy(): Promise<void> {
    const ok = await writeLocalClipboardText(this.code);
    if (this.disposed) return;
    this.message = ok ? (this.isEn ? 'Copied' : '已复制') : (this.isEn ? 'Could not copy' : '复制失败');
  }

  private title(): string {
    if (this.mode === 'add') return this.isEn ? 'Add control' : '添加控件';
    if (this.mode === 'bind') return this.isEn ? 'Edit control' : '编辑控件';
    if (this.mode === 'import') return this.isEn ? 'Import JSON' : '导入 JSON';
    if (this.mode === 'export') return this.isEn ? 'Export JSON' : '导出 JSON';
    return this.isEn ? 'Aim & layout' : '瞄准与布局';
  }

  private typeName(type: string): string {
    if (type === 'key') return this.isEn ? 'Key / mouse' : '按键 / 鼠标';
    if (type === 'fire_aim') return this.isEn ? 'Fire + drag' : '开火并拖动瞄准';
    if (type === 'look_orb') return this.isEn ? 'Right-drag' : '右键拖动';
    if (type === 'wheel') return this.isEn ? 'Shortcut wheel' : '快捷轮盘';
    return this.isEn ? 'WASD stick' : 'WASD 摇杆';
  }

  private triggerName(mode: string): string {
    if (mode === 'hold') return this.isEn ? 'Hold' : '按住';
    if (mode === 'toggle') return this.isEn ? 'Toggle' : '切换';
    if (mode === 'turbo') return this.isEn ? 'Turbo' : '连发';
    return this.isEn ? 'Tap' : '点按';
  }

  @Builder
  private note(label: () => string) {
    Text(label()).width('100%').fontSize(13).fontColor('#C6CFDE').margin({ top: 6, bottom: 4 })
  }

  @Builder
  private chip(label: () => string, selected: () => boolean, action: () => void) {
    Button(label())
      .height(34).fontSize(13).padding({ left: 11, right: 11 })
      .fontColor(selected() ? '#101720' : '#F5F5F7')
      .backgroundColor(selected() ? '#91D2FF' : '#24FFFFFF')
      .margin({ right: 5, bottom: 5 }).onClick(() => { action(); })
  }

  @Builder
  private pickerKey(id: string) {
    Button(id)
      .height(34).constraintSize({ minWidth: 36 }).fontSize(12)
      .padding({ left: 8, right: 8 }).borderRadius(9)
      .fontColor(this.keys.includes(id) ? '#101720' : '#F5F5F7')
      .backgroundColor(this.keys.includes(id) ? '#91D2FF' : '#24FFFFFF')
      .margin({ right: 4, bottom: 5 }).onClick(() => { this.pick(id); })
  }

  @Builder
  private picker() {
    if (this.control.type === 'wheel') {
      this.note(() => this.isEn ? 'Sector 1 is at the top. Drag clockwise and release to trigger.' :
        '1 号扇区在正上方，按顺时针排列。滑向扇区并松开触发。')
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.control.sectors, (s: KbmSector) => {
          this.chip(() => String(s.index + 1), () => s.index === this.sector, () => {
            this.writeKeys();
            this.sector = s.index;
            this.readKeys();
          })
        }, (s: KbmSector) => String(s.index))
      }
    }
    Row() {
      Text(this.keys.join('+') || (this.isEn ? 'Unbound' : '未绑定'))
        .layoutWeight(1).fontSize(15).fontWeight(FontWeight.Bold).fontColor('#91D2FF')
      this.chip(() => this.isEn ? 'Combo' : '组合键', () => this.combo, () => { this.combo = !this.combo; })
      this.chip(() => this.isEn ? 'Clear' : '清空', () => false, () => { this.keys = []; })
    }.width('100%')
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(KBM_MOUSE.concat(KBM_MODIFIERS), (id: string) => {
        this.pickerKey(id)
      }, (id: string) => id)
    }
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(KBM_KEYS, (id: string) => {
        if (!KBM_MODIFIERS.includes(id)) {
          this.pickerKey(id)
        }
      }, (id: string) => id)
    }
  }

  @Builder
  private controlOptions() {
    this.note(() => `${this.typeName(this.control.type)}  ·  ${this.isEn ? 'Size' : '大小'} ${Math.round(this.control.scale * 100)}%`)
    Slider({ value: this.control.scale, min: 0.65, max: 1.5, step: 0.05 })
      .width('100%').onChange((v: number) => { this.control.scale = Math.round(v * 100) / 100; })
    if (this.control.type === 'stick') {
      Flex({ wrap: FlexWrap.Wrap }) {
        this.chip(() => this.isEn ? 'Fixed center' : '固定中心', () => this.control.stickMode === 'fixed', () => {
          this.control.stickMode = 'fixed';
        })
        this.chip(() => this.isEn ? 'Touch center' : '触点为中心', () => this.control.stickMode === 'free', () => {
          this.control.stickMode = 'free';
        })
      }
    } else if (this.control.type === 'key' || this.control.type === 'fire_aim') {
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(KBM_MODES, (mode: string) => {
          this.chip(() => this.triggerName(mode), () => this.control.triggerMode === mode, () => {
            this.control.triggerMode = mode;
          })
        }, (mode: string) => mode)
      }
      if (this.control.triggerMode === 'turbo') {
        this.note(() => `${this.control.turboRateHz} Hz · ` + (this.isEn ? 'Avoid turbo in games with anti-cheat.' :
          '请勿在启用反作弊的游戏中使用连发。'))
        Slider({ value: this.control.turboRateHz, min: 4, max: 12, step: 1 })
          .width('100%').onChange((v: number) => { this.control.turboRateHz = Math.round(v); })
      }
    }
    this.note(() => this.isEn ? 'Haptics' : '触感')
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(KBM_HAPTICS, (h: string, i: number) => {
        this.chip(() => this.isEn ? h : ['关', '轻', '中', '强'][i], () => this.control.haptic === h, () => { this.control.haptic = h; })
      }, (h: string) => h)
    }
    if (this.control.type !== 'look_orb' && this.control.type !== 'stick') {
      this.picker()
    }
  }

  @Builder
  private settings() {
    this.note(() => this.isEn ? 'Gyro aiming' : '陀螺仪瞄准')
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(KBM_GYRO, (g: string, i: number) => {
        this.chip(() => this.isEn ? ['Off', 'Aim / fire', 'Always'][i] : ['关闭', '瞄准 / 开火', '始终开启'][i],
          () => this.profile.gyroMode === g, () => { this.profile.gyroMode = g; })
      }, (g: string) => g)
    }
    if (!this.available) {
      this.note(() => this.isEn ? 'Gyroscope unavailable on this device.' : '此设备陀螺仪不可用。')
    }
    if (this.profile.gyroMode !== 'off') {
      this.note(() => (this.isEn ? 'Gyro sensitivity ' : '陀螺仪灵敏度 ') + this.profile.gyroSensitivity.toFixed(1))
      Slider({ value: this.profile.gyroSensitivity, min: 0.2, max: 3, step: 0.1 })
        .width('100%').onChange((v: number) => { this.profile.gyroSensitivity = Math.round(v * 10) / 10; })
    }
    this.note(() => this.isEn ? 'Drag on empty space' : '空白区域拖动')
    Flex({ wrap: FlexWrap.Wrap }) {
      ForEach(KBM_CAMERA, (mode: string, i: number) => {
        this.chip(() => this.isEn ? ['Look', 'Right-drag', 'Off'][i] : ['转动视角', '右键拖动', '关闭'][i],
          () => this.profile.cameraMode === mode, () => { this.profile.cameraMode = mode; })
      }, (mode: string) => mode)
    }
    if (this.profile.cameraMode === 'fps_look') {
      this.chip(() => this.isEn ? 'Press blank to fire' : '按住空白区域开火', () => this.profile.blankTapMode === 'left', () => {
        this.profile.blankTapMode = this.profile.blankTapMode === 'left' ? 'off' : 'left';
      })
    }
    this.note(() => (this.isEn ? 'Drag sensitivity ' : '拖动灵敏度 ') + this.profile.sensitivity.toFixed(1))
    Slider({ value: this.profile.sensitivity, min: 0.3, max: 3, step: 0.1 })
      .width('100%').onChange((v: number) => { this.profile.sensitivity = Math.round(v * 10) / 10; })
    this.note(() => (this.isEn ? 'Opacity ' : '不透明度 ') + Math.round(this.profile.opacity * 100) + '%')
    Slider({ value: this.profile.opacity, min: 0.2, max: 1, step: 0.05 })
      .width('100%').onChange((v: number) => { this.profile.opacity = Math.round(v * 100) / 100; })
  }

  @Builder
  private share() {
    if (this.mode === 'import') {
      this.note(() => this.isEn ? 'Preview replaces this draft only. Check the bindings and gyro before saving to Custom.' :
        '预览只会替换当前草稿。请核对按键和陀螺仪设置，再保存到自定义布局。')
      TextArea({ text: this.code, placeholder: this.isEn ? 'Paste Android v2 layout JSON' : '粘贴 Android v2 布局 JSON' })
        .id('kbm-import-code').width('100%').height(108).fontSize(12).backgroundColor('#24FFFFFF').fontColor('#F5F5F7')
        .placeholderColor('#99FFFFFF').maxLength(KBM_MAX_BYTES + 1)
        .onChange((text: string) => { this.code = text; this.message = ''; })
      this.chip(() => this.isEn ? 'Paste' : '粘贴', () => false, () => { this.paste(); })
    } else {
      this.note(() => this.isEn ? 'Android v2 · Includes portrait and landscape layouts.' : 'Android v2 · 包含横竖屏布局。')
      this.chip(() => this.isEn ? 'Copy JSON' : '复制 JSON', () => true, () => { this.copy(); })
      Text(this.code).width('100%').fontFamily('monospace').fontSize(12).fontColor('#C6CFDE')
        .copyOption(CopyOptions.LocalDevice)
    }
  }

  build() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Text(this.title()).fontWeight(FontWeight.Bold).fontSize(16).fontColor('#FFFFFF').layoutWeight(1)
        if (this.mode === 'bind') {
          Button(this.isEn ? 'Delete' : '删除').height(32).fontSize(13).backgroundColor('#A83235')
            .onClick(() => { this.onControl(null); })
        }
        Button(this.isEn ? 'Back' : '返回').height(32).fontSize(13).backgroundColor('#24FFFFFF')
          .onClick(() => { this.onDismiss(); })
        if (this.mode !== 'add' && this.mode !== 'export') {
          Button(this.mode === 'import' ? (this.isEn ? 'Preview' : '预览') : (this.isEn ? 'Apply' : '应用'))
            .height(32).fontSize(13).fontColor('#101720').backgroundColor('#91D2FF').onClick(() => { this.apply(); })
        }
      }.width('100%')
      if (this.message) {
        Text(this.message).width('100%').fontSize(13).fontColor('#FFCD89')
      }
      Scroll() {
        Column({ space: 5 }) {
          if (this.mode === 'settings') {
            this.settings()
          } else if (this.mode === 'add') {
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(KBM_TYPES, (type: string) => {
                this.chip(() => this.typeName(type), () => false, () => { this.onAdd(type); })
              }, (type: string) => type)
            }
          } else if (this.mode === 'bind') {
            this.controlOptions()
          } else {
            this.share()
          }
        }.width('100%').alignItems(HorizontalAlign.Start)
      }.width('100%').layoutWeight(1).align(Alignment.TopStart)
    }
    .width('96%').height('94%').constraintSize({ maxWidth: 580, maxHeight: 560 })
    .padding(12).borderRadius(20).backgroundColor('#FF171C28')
    .border({ width: 1, color: '#35FFFFFF' })
  }
}
